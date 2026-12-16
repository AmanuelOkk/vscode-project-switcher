// swiftc Sources/ProjectSwitcher/SwitchAudit.swift Tests/SwitchAuditTests/main.swift -o .build/audit-tests && .build/audit-tests
import Foundation

var check = FocusCheck()
precondition(!check.confirmed(matches: true, elapsedMS: 150))
precondition(!check.confirmed(matches: true, elapsedMS: 300))
precondition(!check.confirmed(matches: false, elapsedMS: 650))
precondition(!check.confirmed(matches: true, elapsedMS: 800))
precondition(check.confirmed(matches: true, elapsedMS: 950))
precondition(!check.confirmed(matches: false, elapsedMS: 1100))

let fm = FileManager.default
let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? fm.removeItem(at: folder) }
precondition(SwitchSummary.read(from: folder).accuracy == nil)
var event = SwitchAudit(time: Date(), source: "test", requested: "One", windowID: UUID())
event.observed = "Two"
event.outcome = "mismatch"
try event.append(in: folder)
event.outcome = "superseded"
try event.append(in: folder)
let file = folder.appendingPathComponent("switches.jsonl")
let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
let records = try lines.map { try decoder.decode(SwitchAudit.self, from: Data($0.utf8)) }
precondition(records.map(\.outcome) == ["mismatch", "superseded"])
precondition(records.first?.observed == "Two")
let attributes = try fm.attributesOfItem(atPath: file.path)
precondition(attributes[.posixPermissions] as? Int == 0o600)
try fm.moveItem(at: file, to: folder.appendingPathComponent("switches.previous.jsonl"))
for result in ["confirmed", "mismatch", "confirmed", "confirmed", "blocked", "stale-id"] {
    event.outcome = result
    try event.append(in: folder)
}
let summary = SwitchSummary.read(from: folder)
precondition(summary.accuracy == 0.6 && summary.excluded == 3 && summary.blocked == 2)
precondition(summary.recent.count == 2 && !summary.incomplete)
try Data(count: 5_000_000).write(to: file)
try event.append(in: folder)
precondition(fm.fileExists(atPath: folder.appendingPathComponent("switches.previous.jsonl").path))
precondition(SwitchSummary.read(from: folder).incomplete)
print("Accuracy, focus timing, audit data, permissions and rotation passed")
