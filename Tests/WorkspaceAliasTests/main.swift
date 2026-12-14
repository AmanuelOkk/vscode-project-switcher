// Run with swiftc Sources/ProjectSwitcher/Workspace{Aliases,Files}.swift Tests/WorkspaceAliasTests/main.swift -o .build/alias-tests && .build/alias-tests
import Foundation

func testAliases() throws {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
    func workspace(_ name: String) throws -> URL {
        let folder = directory.appendingPathComponent("Workspaces/\(name)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("workspace.json")
        try Data(#"{"folders":[{"path":"/tmp/source"}]}"#.utf8).write(to: file)
        return file
    }
    let first = try workspace("1")
    let title = "Untitled (Workspace)"
    precondition(WorkspaceFiles.isUntitled(title))
    precondition(WorkspaceFiles.isUntitled("Untitled Workspace"))
    precondition(!WorkspaceFiles.isUntitled("Untitled"))
    let files = WorkspaceFiles(supportDirectory: directory)
    precondition(files.file(for: title, frame: nil, among: [nil]) == first)
    precondition(WorkspaceFiles.readFolders(first) == ["source"])
    let second = try workspace("2")
    let ambiguous = WorkspaceFiles(supportDirectory: directory)
    precondition(ambiguous.file(for: title, frame: nil, among: [nil, nil]) == nil)

    var aliases = WorkspaceAliases(defaults: defaults)
    let a = UUID(), b = UUID()
    aliases.set("First", file: first, id: a)
    aliases.set("Second", file: second, id: b)
    aliases = WorkspaceAliases(defaults: defaults)
    precondition(aliases.name(file: first, id: b) == "First")
    aliases.set(nil, file: first, id: b)
    precondition(WorkspaceAliases(defaults: defaults).name(file: first, id: a) == nil)
    precondition(aliases.name(file: second, id: a) == "Second")
    aliases.set("Temporary", file: nil, id: a)
    precondition(aliases.name(file: nil, id: a) == "Temporary")
    precondition(aliases.name(file: nil, id: b) == nil)
    aliases.retainWindows([b])
    precondition(aliases.name(file: nil, id: a) == nil)
}

try testAliases()
print("Workspace alias tests passed")
