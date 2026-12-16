import Foundation
import OSLog

struct FocusCheck {
    private var consecutive = 0

    mutating func confirmed(matches: Bool, elapsedMS: Int) -> Bool {
        consecutive = matches ? consecutive + 1 : 0
        return consecutive >= 2 && elapsedMS >= 600
    }
}

struct SwitchAudit: Codable {
    let time: Date
    let source: String
    let requested: String
    let windowID: UUID
    var route = "none"
    var observed: String?
    var elapsedMS = 0
    var outcome = "rejected"
    var actionError: Int32?

    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/VS Code Project Switcher", isDirectory: true)
    }

    func append(in folder: URL = directory) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let file = folder.appendingPathComponent("switches.jsonl")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var line = try encoder.encode(self)
        line.append(10)
        if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size + line.count > 5_000_000 {
            let old = folder.appendingPathComponent("switches.previous.jsonl")
            if fm.fileExists(atPath: old.path) { try fm.removeItem(at: old) }
            try fm.moveItem(at: file, to: old)
        }
        if !fm.fileExists(atPath: file.path) {
            guard fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
            else { throw CocoaError(.fileWriteUnknown) }
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
    }

    static let enabledKey = "recordWorkspaceSwitches"

    static let didRecord = Notification.Name("SwitchAudit.didRecord")

    func record() {
        guard UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true else { return }
        do {
            try append()
            NotificationCenter.default.post(name: Self.didRecord, object: nil)
        }
        catch { Logger().error("Failed to write switch audit: \(error.localizedDescription)") }
    }
}

struct SwitchSummary: Sendable {
    var confirmed = 0
    var mismatches = 0
    var excluded = 0
    var blocked = 0
    var incomplete = false
    var recent: [SwitchAudit] = []
    var observed: Int { confirmed + mismatches }
    var accuracy: Double? { observed == 0 ? nil : Double(confirmed) / Double(observed) }

    static func read(from folder: URL = SwitchAudit.directory) -> Self {
        var result = Self()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for name in ["switches.previous.jsonl", "switches.jsonl"] {
            let url = folder.appendingPathComponent(name)
            let data: Data
            do { data = try Data(contentsOf: url) }
            catch CocoaError.fileReadNoSuchFile { continue }
            catch { result.incomplete = true; continue }
            for line in data.split(separator: 10) {
                if Task.isCancelled { return result }
                guard let event = try? decoder.decode(SwitchAudit.self, from: line) else {
                    result.incomplete = true
                    continue
                }
                switch event.outcome {
                case "confirmed": result.confirmed += 1
                case "mismatch":
                    result.mismatches += 1
                    result.recent.insert(event, at: 0)
                    if result.recent.count > 3 { result.recent.removeLast() }
                case "blocked", "stale-id", "stale-or-ambiguous":
                    result.blocked += 1
                    result.excluded += 1
                default: result.excluded += 1
                }
            }
        }
        return result
    }
}
