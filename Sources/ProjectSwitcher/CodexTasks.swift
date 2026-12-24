import Foundation
import SQLite3

actor CodexTasks {
    struct Entry: Decodable {
        let id: UUID?
        let name: String
        let namedProfile: Bool?
        let roots: [String]
    }

    struct Activity {
        let state: String
        let date: Date
        var provider = "Codex"
        var model: String?
    }

    private var cache: [String: Activity] = [:]

    static func state(in data: Data) -> String? {
        // Work backwards so a reply or a terminal event supersedes its request.
        var completed = Set<String>()
        var accepted = Set<String>()
        var latestCall: (name: String, pending: Bool)?
        for line in data.split(separator: 10, omittingEmptySubsequences: false).dropLast().reversed() {
            guard let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let payload = event["payload"] as? [String: Any] else { continue }
            if event["type"] as? String == "response_item" {
                let type = payload["type"] as? String
                if type == "message", payload["role"] as? String == "user" { return "Running" }
                guard let id = payload["call_id"] as? String else { continue }
                if type == "function_call_output" || type == "custom_tool_call_output" {
                    completed.insert(id)
                    // Async acknowledgements mean the question was delivered, not answered.
                    if let output = payload["output"] as? String, output.contains("accepted"),
                       let result = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any],
                       result["accepted"] as? Bool == true { accepted.insert(id) }
                } else if type == "function_call" || type == "custom_tool_call",
                          let name = payload["name"] as? String {
                    let pending = !completed.contains(id)
                    if latestCall == nil { latestCall = (name, pending) }
                    if name == "request_user_input" { return pending ? "Waiting for input" : "Running" }
                    if name == "request_user_input_async", accepted.contains(id) {
                        if let call = latestCall, call.pending {
                            return call.name == "sleep" ? "Waiting for input" : "Running"
                        }
                        return "Input requested"
                    }
                }
                continue
            }
            guard event["type"] as? String == "event_msg" else { continue }
            switch payload["type"] as? String {
            case "task_started", "user_message": return "Running"
            case "task_complete": return "Done"
            case "turn_aborted", "task_aborted": return "Stopped"
            case "error": return "Error"
            default: continue
            }
        }
        return nil
    }

    static func summary(_ activities: [Activity], now: Date) -> String? {
        let recent = activities.filter { now.timeIntervalSince($0.date) < 86400 }
        let active = recent.filter { now.timeIntervalSince($0.date) < 900 }
        if active.contains(where: {
            $0.state == "Waiting for input" ||
                ($0.state == "Input requested" && now.timeIntervalSince($0.date) >= 15)
        }) { return "Waiting for input" }
        let running = active.filter { $0.state == "Running" || $0.state == "Input requested" }
        if !running.isEmpty { return running.count == 1 ? "Running" : "\(running.count) running" }
        guard let last = recent.max(by: { $0.date < $1.date }) else { return nil }
        return ["Running", "Input requested", "Waiting for input"].contains(last.state) ? "Unknown" : last.state
    }

    struct Report: Decodable {
        let provider: String?
        let model: String?
        let root: String
        let state: String
    }

    private func catalogFiles() -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("workspace-switcher-\(getuid())")
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: folder.path),
              attrs[.type] as? FileAttributeType == .typeDirectory,
              attrs[.ownerAccountID] as? UInt32 == getuid(),
              let mode = attrs[.posixPermissions] as? Int, mode & 0o077 == 0,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return files
    }

    private func catalog(_ files: [URL]) -> [Entry] {
        files.compactMap { file in
            guard file.lastPathComponent.hasPrefix("window-"), file.pathExtension == "json",
                  let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  date.timeIntervalSinceNow > -90, let data = try? Data(contentsOf: file)
            else { return nil }
            return try? JSONDecoder().decode(Entry.self, from: data)
        }
    }

    static func matchingRoot(_ path: String, in roots: Set<String>) -> String? {
        guard path.hasPrefix("/") else { return nil }
        var current = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
        while !roots.contains(current) {
            guard current != "/", !current.isEmpty else { return nil }
            current = (current as NSString).deletingLastPathComponent
        }
        return current
    }

    private(set) var details = [UUID: String]()
    private(set) var namedProfiles = Set<UUID>()

    func read(_ windows: [UUID: String]) -> [UUID: String] {
        details.removeAll()
        namedProfiles.removeAll()
        let files = catalogFiles()
        let entries = catalog(files)
        var destinations: [UUID: [String]] = [:]
        for (id, project) in windows {
            let name = project.replacingOccurrences(of: #" \(Workspace\)$"#, with: "", options: .regularExpression)
            let matches = entries.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            let bound = matches.filter { $0.id == id }
            if bound.count == 1 {
                destinations[id] = bound[0].roots
                if bound[0].namedProfile == true { namedProfiles.insert(id) }
            } else if bound.isEmpty, matches.count == 1, windows.values.filter({ $0 == project }).count == 1 {
                destinations[id] = matches[0].roots
                if matches[0].namedProfile == true { namedProfiles.insert(id) }
            }
        }
        let roots = Set(destinations.values.joined())
        guard !roots.isEmpty else { return [:] }
        var tasks = codexActivities(roots)
        let now = Date()
        for file in files where file.lastPathComponent.hasPrefix("activity-") && file.pathExtension == "json" {
            guard let attrs = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  attrs.isRegularFile == true, attrs.isSymbolicLink != true,
                  let size = attrs.fileSize, size < 16384, let date = attrs.contentModificationDate,
                  now.timeIntervalSince(date) < 86400,
                  let data = try? Data(contentsOf: file), let report = try? JSONDecoder().decode(Report.self, from: data),
                  let root = Self.matchingRoot(report.root, in: roots), ["Running", "Waiting for input", "Done", "Stopped", "Error"].contains(report.state)
            else { continue }
            tasks[root, default: []].append(Activity(state: report.state, date: date,
                provider: report.provider ?? "AI", model: report.model))
        }
        var result = [UUID: String]()
        for (id, folders) in destinations {
            let activities = Set(folders).flatMap { tasks[$0] ?? [] }
            result[id] = Self.summary(activities, now: now)
            let groups = Dictionary(grouping: activities) { activity in
                activity.provider + (activity.model.map { " (" + $0 + ")" } ?? "")
            }
            let lines = groups.keys.sorted().compactMap { name -> String? in
                guard let state = Self.summary(groups[name] ?? [], now: now) else { return nil }
                return name + " · " + state
            }
            if !lines.isEmpty { details[id] = lines.joined(separator: "\n") }
        }
        return result
    }

    private func codexActivities(_ roots: Set<String>) -> [String: [Activity]] {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(home.appendingPathComponent("state_5.sqlite").path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK
        else { return [:] }
        let query = """
            SELECT cwd, rollout_path, model FROM threads
            WHERE archived = 0 AND source = 'vscode' AND updated_at >= strftime('%s','now') - 86400
            ORDER BY updated_at DESC LIMIT 256
            """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        if sqlite3_prepare_v2(db, query, -1, &statement, nil) != SQLITE_OK {
            let legacy = query.replacingOccurrences(of: ", model FROM", with: ", NULL FROM")
            guard sqlite3_prepare_v2(db, legacy, -1, &statement, nil) == SQLITE_OK else { return [:] }
        }
        var next: [String: Activity] = [:]
        var tasks: [String: [Activity]] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let cwd = sqlite3_column_text(statement, 0), let path = sqlite3_column_text(statement, 1) else { continue }
            guard let root = Self.matchingRoot(String(cString: cwd), in: roots) else { continue }
            let file = URL(fileURLWithPath: String(cString: path)).standardizedFileURL
            guard file.path.hasPrefix(home.appendingPathComponent("sessions").path + "/"), file.pathExtension == "jsonl",
                  let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { continue }
            var activity: Activity
            if let previous = cache[file.path], previous.date == date {
                activity = previous
            } else {
                guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
                defer { try? handle.close() }
                guard let size = try? handle.seekToEnd(),
                      (try? handle.seek(toOffset: size - min(size, 524288))) != nil,
                      let data = try? handle.read(upToCount: 524288) else { continue }
                activity = Activity(state: Self.state(in: data) ?? "Unknown", date: date)
            }
            activity.model = sqlite3_column_text(statement, 2).map { String(cString: $0) }
            next[file.path] = activity
            tasks[root, default: []].append(activity)
        }
        cache = next
        return tasks
    }
}
