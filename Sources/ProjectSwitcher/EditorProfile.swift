import Foundation
import Darwin

enum EditorProfile {
    static func isCustom(_ arguments: [String], defaultDirectory: URL) -> Bool {
        for (index, argument) in arguments.enumerated() {
            if argument == "--" { break }
            let parts = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let flag = parts.first, ["--user-data-dir", "--extensions-dir"].contains(String(flag)) else { continue }
            let value = parts.count == 2 ? String(parts[1]) : arguments.dropFirst(index + 1).first
            guard let value, !value.isEmpty else { continue }
            let expected = flag == "--user-data-dir" ? defaultDirectory :
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                    defaultDirectory.lastPathComponent == "Code" ? ".vscode/extensions" : ".vscode-insiders/extensions")
            if URL(fileURLWithPath: value).standardizedFileURL.path != expected.standardizedFileURL.path { return true }
        }
        return false
    }

    static func isCustom(pid: pid_t, insiders: Bool) -> Bool {
        // KERN_PROCARGS2 includes environment data after argv. Only inspect the argc arguments.
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = Int(sysconf(_SC_ARG_MAX))
        guard size > 4 else { return false }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return false }
        let count = bytes.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        guard count > 0, let end = bytes[4..<size].firstIndex(of: 0),
              let start = bytes[(end+1)..<size].firstIndex(where: { $0 != 0 }) else { return false }
        var cursor = start
        var arguments = [String]()
        for _ in 0..<count {
            guard let next = bytes[cursor..<size].firstIndex(of: 0) else { return false }
            arguments.append(String(decoding: bytes[cursor..<next], as: UTF8.self))
            cursor = next + 1
        }
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return isCustom(arguments, defaultDirectory: base.appendingPathComponent(insiders ? "Code - Insiders" : "Code"))
    }
}
