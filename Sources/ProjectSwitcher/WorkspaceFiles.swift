import CoreGraphics
import Foundation

struct WorkspaceFiles {
    private struct WorkspaceFile: Decodable {
        struct Folder: Decodable {
            let name: String?
            let path: String?
            let uri: String?

            func label(relativeTo directory: URL) -> String? {
                if let name, !name.isEmpty { return name }
                if let path, !path.isEmpty {
                    return URL(fileURLWithPath: path, relativeTo: directory).standardizedFileURL.lastPathComponent
                }
                if let uri, let url = URL(string: uri) {
                    return url.lastPathComponent.isEmpty ? url.host : url.lastPathComponent
                }
                return nil
            }
        }
        let folders: [Folder]
    }

    private struct Storage: Decodable {
        struct Window: Decodable {
            struct Workspace: Decodable { let configURIPath: String }
            struct Geometry: Decodable {
                let x: CGFloat?
                let y: CGFloat?
                let width: CGFloat?
                let height: CGFloat?

                var frame: CGRect? {
                    guard let x, let y, let width, let height else { return nil }
                    return CGRect(x: x, y: y, width: width, height: height)
                }
            }
            let workspaceIdentifier: Workspace?
            let folder: String?
            let uiState: Geometry?
        }

        struct WindowsState: Decodable {
            let openedWindows: [Window]?
            let lastActiveWindow: Window?
        }
        let windowsState: WindowsState?
    }

    private struct WorkspaceReference: Decodable {
        let workspace: String
    }

    private let untitledFiles: Set<URL>
    private let namedFiles: [String: Set<URL>]
    private let savedFrames: [URL: CGRect]
    private let standaloneFolders: Set<String>

    init(supportDirectory: URL) {
        let decoder = JSONDecoder()
        let workspaces = supportDirectory.appendingPathComponent("Workspaces", isDirectory: true)
        var untitled: Set<URL> = []
        for directory in Self.children(of: workspaces) {
            let file = directory.appendingPathComponent("workspace.json").standardizedFileURL
            if FileManager.default.fileExists(atPath: file.path) { untitled.insert(file) }
        }
        untitledFiles = untitled

        var named: [String: Set<URL>] = [:]
        func index(_ uri: String) -> URL? {
            guard let file = URL(string: uri)?.standardizedFileURL, file.isFileURL else { return nil }
            if file.pathExtension == "code-workspace", FileManager.default.fileExists(atPath: file.path) {
                named[file.deletingPathExtension().lastPathComponent, default: []].insert(file)
                return file
            }
            return untitled.contains(file) ? file : nil
        }

        var frames: [URL: CGRect] = [:]
        var folders: Set<String> = []
        let storageFile = supportDirectory.appendingPathComponent("User/globalStorage/storage.json")
        if let data = try? Data(contentsOf: storageFile),
           let state = try? decoder.decode(Storage.self, from: data).windowsState {
            let savedWindows = (state.openedWindows ?? []) + [state.lastActiveWindow].compactMap { $0 }
            for window in savedWindows {
                if let uri = window.folder, let folder = URL(string: uri) {
                    folders.insert(folder.lastPathComponent)
                }
                if let uri = window.workspaceIdentifier?.configURIPath, let file = index(uri), frames[file] == nil {
                    frames[file] = window.uiState?.frame
                }
            }
        }

        // Workspace storage also covers named workspaces opened since the last saved window layout.
        let workspaceStorage = supportDirectory.appendingPathComponent("User/workspaceStorage", isDirectory: true)
        for directory in Self.children(of: workspaceStorage) {
            let file = directory.appendingPathComponent("workspace.json")
            if let data = try? Data(contentsOf: file), let reference = try? decoder.decode(WorkspaceReference.self, from: data) {
                _ = index(reference.workspace)
            }
        }

        namedFiles = named
        savedFrames = frames
        standaloneFolders = folders
    }

    static func titleKey(_ title: String) -> String {
        let suffix = " (Workspace)"
        if title.localizedCaseInsensitiveCompare("Untitled Workspace") == .orderedSame {
            return "Untitled"
        }
        return title.hasSuffix(suffix) ? String(title.dropLast(suffix.count)) : title
    }

    func hasWorkspace(for title: String) -> Bool {
        let name = Self.titleKey(title)
        return (name == "Untitled" && title != name) ? !untitledFiles.isEmpty : namedFiles[name] != nil
    }

    static func isUntitled(_ title: String) -> Bool {
        title != "Untitled" && titleKey(title) == "Untitled"
    }

    func file(for title: String, frame: CGRect?, among liveFrames: [CGRect?]) -> URL? {
        let name = Self.titleKey(title)
        let isUntitled = name == "Untitled" && title != name
        let candidates = isUntitled ? untitledFiles : (namedFiles[name] ?? [])
        if candidates.isEmpty { return nil }

        if let frame, liveFrames.compactMap({ $0 }).filter({ Self.matches($0, frame) }).count == 1 {
            let matches = candidates.filter { file in
                savedFrames[file].map { Self.matches($0, frame) } ?? false
            }
            if matches.count == 1, let file = matches.first { return file }
        }

        let isClearlyWorkspace = isUntitled || title != name || !standaloneFolders.contains(name)
        if isClearlyWorkspace, candidates.count == 1, liveFrames.count == 1, let file = candidates.first {
            return file
        }
        return nil
    }

    static func readFolders(_ file: URL) -> [String] {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        guard let data = try? Data(contentsOf: file),
              let workspace = try? decoder.decode(WorkspaceFile.self, from: data) else { return [] }
        return workspace.folders.compactMap { $0.label(relativeTo: file.deletingLastPathComponent()) }
    }

    private static func children(of directory: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    }

    private static func matches(_ left: CGRect, _ right: CGRect) -> Bool {
        abs(left.minX - right.minX) <= 2 && abs(left.minY - right.minY) <= 2
            && abs(left.width - right.width) <= 2 && abs(left.height - right.height) <= 2
    }
}
