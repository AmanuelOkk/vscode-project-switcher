// swiftc Sources/ProjectSwitcher/CrashReport.swift Tests/CrashReportTests/main.swift -o .build/crash-tests && .build/crash-tests
import Foundation

let sample = """
{"bundleID":"local.vscode-project-switcher","bug_type":"309","app_version":"1.2.1","build_version":"4","os_version":"macOS 15.1 (24B83)","incident_id":"private"}
{"procName":"ProjectSwitcher","procPath":"/Users/private","exception":{"type":"EXC_BAD_ACCESS","signal":"SIGSEGV","message":"private"},"threads":[{"triggered":true,"frames":[{"imageIndex":-1,"imageOffset":1},{"imageIndex":1,"imageOffset":2},{"imageIndex":0,"imageOffset":123,"symbol":"private"}]}],"usedImages":[{"name":"ProjectSwitcher"},{"name":"private"}]}
"""
let expected = "Project Switcher 1.2.1 (build 4)\nmacOS 15.1 (24B83)\nEXC_BAD_ACCESS / SIGSEGV\nApp frame offsets: 123"
let data = Data(sample.utf8)
precondition(CrashReport.summary(data) == expected)
for field in ["local.vscode-project-switcher", "309", "ProjectSwitcher"] {
    precondition(CrashReport.summary(Data(sample.replacingOccurrences(of: field, with: "other").utf8)) == nil)
}
let unsafe = sample.replacingOccurrences(of: "1.2.1", with: "/Users/private")
precondition(CrashReport.summary(Data(unsafe.utf8))?.contains("private") == false)
precondition(CrashReport.summary(data.prefix(50)) == nil)
let fm = FileManager.default
let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: dir, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: dir) }
let file = dir.appendingPathComponent("ProjectSwitcher-2026-12-17.ips")
try data.write(to: file)
try Data("invalid".utf8).write(to: dir.appendingPathComponent("ProjectSwitcher-new.ips"))
let report = try CrashReport.latest(in: dir, after: .distantPast)!
precondition(report.text == expected)
let repeated = try CrashReport.latest(in: dir, after: report.date)
precondition(repeated == nil)
try fm.removeItem(at: file)
try data.write(to: dir.appendingPathComponent("OtherApp.ips"))
try fm.createSymbolicLink(at: file, withDestinationURL: dir.appendingPathComponent("OtherApp.ips"))
let unrelated = try CrashReport.latest(in: dir, after: .distantPast)
precondition(unrelated == nil)
print("Crash report tests passed")
