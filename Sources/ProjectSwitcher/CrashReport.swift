import Foundation

enum CrashReport {
    static let enabledKey = "offerCrashReports"

    // macOS writes a one-line JSON header followed by a separate JSON document.
    // Only copy validated fields. Exception messages and symbols can contain user data.
    static func summary(_ data: Data) -> String? {
        guard let newline = data.firstIndex(of: 10),
              let header = try? JSONSerialization.jsonObject(with: data[..<newline]) as? [String: Any],
              header["bundleID"] as? String == "local.vscode-project-switcher",
              header["bug_type"] as? String == "309",
              let body = try? JSONSerialization.jsonObject(with: data.dropFirst(newline + 1)) as? [String: Any],
              body["procName"] as? String == "ProjectSwitcher",
              let exception = body["exception"] as? [String: Any] else { return nil }

        func field(_ value: Any?, _ pattern: String) -> String {
            guard let text = value as? String, text.count <= 40,
                  text.range(of: pattern, options: .regularExpression) == text.startIndex..<text.endIndex
            else { return "unknown" }
            return text
        }
        let version = field(header["app_version"], "[0-9.]+")
        let build = field(header["build_version"], "[0-9.]+")
        let os = field(header["os_version"], #"macOS [0-9.]+( \([A-Za-z0-9]+\))?"#)
        let type = field(exception["type"], "EXC_[A-Z_]+")
        let signal = field(exception["signal"], "SIG[A-Z0-9]+")
        var lines = ["Project Switcher \(version) (build \(build))", os, "\(type) / \(signal)"]
        if let threads = body["threads"] as? [[String: Any]],
           let frames = threads.first(where: { $0["triggered"] as? Bool == true })?["frames"] as? [[String: Any]],
           let images = body["usedImages"] as? [[String: Any]] {
            let offsets = frames.compactMap { frame -> String? in
                guard let index = frame["imageIndex"] as? Int, images.indices.contains(index),
                      images[index]["name"] as? String == "ProjectSwitcher",
                      let offset = frame["imageOffset"] as? UInt else { return nil }
                return String(offset)
            }.prefix(8)
            if !offsets.isEmpty { lines.append("App frame offsets: " + offsets.joined(separator: ", ")) }
        }
        return lines.joined(separator: "\n")
    }

    static func latest(in directory: URL, after cutoff: Date) throws -> (date: Date, text: String)? {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var result: (date: Date, text: String)?
        for file in files where file.lastPathComponent.hasPrefix("ProjectSwitcher-") && file.pathExtension == "ips" {
            guard let info = try? file.resourceValues(forKeys: keys),
                  info.isRegularFile == true, info.isSymbolicLink == false,
                  let size = info.fileSize, size <= 8 * 1024 * 1024,
                  let date = info.contentModificationDate, date > (result?.date ?? cutoff),
                  let data = try? Data(contentsOf: file), let text = summary(data) else { continue }
            result = (date, text)
        }
        return result
    }
}
