import AppKit
@preconcurrency import ApplicationServices
import SwiftUI

struct CodeWindow: Identifiable, Equatable {
    enum Target: Equatable {
        case window(AXUIElement)
        case menuItem(AXUIElement)

        static func == (left: Self, right: Self) -> Bool {
            switch (left, right) {
            case (.window(let left), .window(let right)), (.menuItem(let left), .menuItem(let right)):
                CFEqual(left, right)
            default:
                false
            }
        }
    }

    let id: UUID
    let target: Target
    let application: NSRunningApplication
    let customProfile: Bool
    let title: String
    let project: String
    let workspaceFile: URL?
    let alias: String?
    var displayName: String { alias ?? project }
    let rootFolders: [String]
    let isActive: Bool
    let isMinimized: Bool

    static func == (left: Self, right: Self) -> Bool {
        left.id == right.id && left.target == right.target && left.title == right.title
            && left.customProfile == right.customProfile && left.alias == right.alias && left.workspaceFile == right.workspaceFile
            && left.project == right.project && left.rootFolders == right.rootFolders
            && left.isActive == right.isActive && left.isMinimized == right.isMinimized
    }
}

@MainActor
final class CodeWindows: ObservableObject {
    @Published var namedProfiles = Set<UUID>()
    @Published var activityDetails = [UUID: String]()
    @Published var codexStatuses: [UUID: String] = [:]
    @Published private(set) var windows: [CodeWindow] = []
    @Published private(set) var hasPermission = false
    @Published private(set) var editorIsRunning = false
    @Published private(set) var switchError: String?

    private static let bundleIDs: Set<String> = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]
    private var aliases = WorkspaceAliases()
    private var workspaceIndexes: [String: (refreshed: Date, files: WorkspaceFiles)] = [:]

    func requestAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        refresh()
    }

    func refresh() {
        let trusted = AXIsProcessTrusted()
        if hasPermission != trusted { hasPermission = trusted }
        guard trusted else {
            if !windows.isEmpty { windows = [] }
            return
        }

        let workspace = NSWorkspace.shared
        let editors = workspace.runningApplications.filter {
            Self.bundleIDs.contains($0.bundleIdentifier ?? "") && !$0.isTerminated
        }
        let isRunning = !editors.isEmpty
        if editorIsRunning != isRunning { editorIsRunning = isRunning }
        let activePID = workspace.frontmostApplication?.processIdentifier

        let updated = editors.flatMap { editor -> [CodeWindow] in
            let pid = editor.processIdentifier
            let customProfile = windows.first { $0.application == editor }?.customProfile
                ?? EditorProfile.isCustom(pid: pid, insiders: editor.bundleIdentifier == "com.microsoft.VSCodeInsiders")
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.25)
            let elements = attribute(app, kAXWindowsAttribute) as? [AXUIElement]
            let menu = windowMenuItems(in: app)
            guard elements != nil || !menu.isEmpty else {
                return windows.filter { $0.application.processIdentifier == pid }
            }
            let focused = activePID == pid ? attribute(app, kAXFocusedWindowAttribute) : nil
            let visible = (elements ?? []).compactMap { window -> (target: CodeWindow.Target, title: String)? in
                if let subrole = attribute(window, kAXSubroleAttribute) as? String,
                   subrole != kAXStandardWindowSubrole { return nil }
                guard let title = attribute(window, kAXTitleAttribute) as? String, !title.isEmpty else { return nil }
                return (.window(window), title)
            }
            // AXWindows can omit windows in other Spaces. AppKit also lists them in the Window menu.
            var visibleCounts = Dictionary(visible.map { ($0.title, 1) }, uniquingKeysWith: +)
            let otherSpaces = menu.compactMap { item, title -> (target: CodeWindow.Target, title: String)? in
                if let count = visibleCounts[title], count > 0 {
                    visibleCounts[title] = count - 1
                    return nil
                }
                return (.menuItem(item), title)
            }
            let titled = (visible + otherSpaces).map {
                (target: $0.target, title: $0.title, project: Self.projectTitle(from: $0.title))
            }
            let files = titled.isEmpty ? nil : workspaceFiles(for: editor)
            let frames = titled.map { entry in
                guard files?.hasWorkspace(for: entry.project) == true,
                      case .window(let window) = entry.target else { return nil as CGRect? }
                return windowFrame(window)
            }
            let grouped = Dictionary(grouping: titled.indices) { WorkspaceFiles.titleKey(titled[$0].project) }
            let previous = windows.filter { $0.application.processIdentifier == pid }
            let matches = matchWindows(
                previous: previous.map { ($0.target, $0.title, $0.id) },
                current: titled.map { ($0.target, $0.title) }
            ) { target in
                if case .window = target { return true }
                return false
            }
            return titled.enumerated().map { index, entry in
                let original = matches[index].map { previous[$0] }
                let peers = grouped[WorkspaceFiles.titleKey(entry.project)] ?? [index]
                let file = files?.file(for: entry.project, frame: frames[index], among: peers.map { frames[$0] })
                // A cached extension row must never point at a different project.
                let id = original.flatMap {
                    $0.project == entry.project && $0.workspaceFile == file ? $0.id : nil
                } ?? UUID()
                let alias = WorkspaceFiles.isUntitled(entry.project) ? aliases.name(file: file, id: id) : nil
                let isActive: Bool
                let isMinimized: Bool
                switch entry.target {
                case .window(let window):
                    isActive = focused.map { CFEqual($0, window) } ?? false
                    isMinimized = attribute(window, kAXMinimizedAttribute) as? Bool ?? false
                case .menuItem:
                    isActive = false
                    isMinimized = original?.isMinimized ?? false
                }
                return CodeWindow(
                    id: id,
                    target: entry.target,
                    application: editor,
                    customProfile: customProfile,
                    title: entry.title,
                    project: entry.project,
                    workspaceFile: file,
                    alias: alias,
                    rootFolders: file.map(WorkspaceFiles.readFolders) ?? [],
                    isActive: isActive,
                    isMinimized: isMinimized
                )
            }
        }.sorted { left, right in
            let byProject = left.displayName.localizedStandardCompare(right.displayName)
            return byProject == .orderedSame ? left.id.uuidString < right.id.uuidString : byProject == .orderedAscending
        }
        aliases.retainWindows(Set(updated.filter { WorkspaceFiles.isUntitled($0.project) }.map(\.id)))
        if windows != updated { windows = updated }
    }

    private var currentAttempt = UUID()

    @discardableResult
    func activate(_ selected: CodeWindow, source: String) async -> Bool {
        let token = UUID()
        currentAttempt = token
        let start = ProcessInfo.processInfo.systemUptime
        func elapsed() -> Int { Int((ProcessInfo.processInfo.systemUptime - start) * 1000) }
        var audit = SwitchAudit(time: Date(), source: source, requested: selected.project, windowID: selected.id)
        audit.outcome = "blocked"
        defer {
            audit.elapsedMS = elapsed()
            audit.record()
            if currentAttempt == token {
                switch audit.outcome {
                case "confirmed": switchError = nil
                case "blocked": switchError = "Switch blocked. Check the refreshed list and select the workspace again."
                default: switchError = "Couldn’t verify the requested window."
                }
                refresh()
            }
        }
        refresh()
        let rows = windows.filter { $0.id == selected.id }
        guard hasPermission, !selected.application.isTerminated, !Task.isCancelled,
              rows.count == 1, let window = rows.first,
              window.project == selected.project, window.application == selected.application,
              window.workspaceFile == selected.workspaceFile,
              window.displayName == selected.displayName else { return false }

        let editor = window.application
        let app = AXUIElementCreateApplication(editor.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        func belongsToEditor(_ element: AXUIElement) -> Bool {
            var pid: pid_t = 0
            return AXUIElementGetPid(element, &pid) == .success && pid == editor.processIdentifier
        }

        switch window.target {
        case .window(let element):
            audit.route = "window"
            guard belongsToEditor(element),
                  let live = attribute(app, kAXWindowsAttribute) as? [AXUIElement],
                  live.contains(where: { CFEqual($0, element) }),
                  attribute(element, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
                  attribute(element, kAXTitleAttribute) as? String == window.title else { return false }
            editor.unhide()
            if attribute(element, kAXMinimizedAttribute) as? Bool == true {
                AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            editor.activate()
            let raised = AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            let main = AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            if raised != .success && main != .success { audit.actionError = raised.rawValue }
        case .menuItem(let item):
            audit.route = "menu"
            // Read the menu again without activating VS Code or raising its last window.
            let entries = menuItems("Window", in: app).map {
                ($0, attribute($0, kAXTitleAttribute) as? String)
            }
            guard belongsToEditor(item),
                  window.title == selected.title,
                  windows.filter({ $0.application == editor && $0.title == window.title }).count == 1,
                  let boundary = entries.lastIndex(where: { $0.1 == "Bring All to Front" }),
                  validatedMenuTarget(expected: item, title: window.title,
                      entries: Array(entries.dropFirst(boundary + 1)),
                      enabled: attribute(item, kAXEnabledAttribute) as? Bool == true),
                  attribute(item, kAXTitleAttribute) as? String == window.title else { return false }
            let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
            if result == .success {
                editor.unhide()
                if !editor.isActive { editor.activate() }
            } else {
                audit.actionError = result.rawValue
            }
        }

        var check = FocusCheck()
        repeat {
            try? await Task.sleep(for: .milliseconds(150))
            guard token == currentAttempt, !Task.isCancelled else {
                audit.outcome = "superseded"
                return false
            }
            var matches = false
            audit.observed = nil
            if editor.isActive, let focused = attribute(app, kAXFocusedWindowAttribute),
               CFGetTypeID(focused) == AXUIElementGetTypeID(),
               let title = attribute(focused as! AXUIElement, kAXTitleAttribute) as? String, !title.isEmpty {
                let project = Self.projectTitle(from: title)
                audit.observed = project
                switch window.target {
                case .window(let element):
                    matches = CFEqual(element, focused) && project == window.project
                case .menuItem:
                    matches = title == window.title
                }
            }
            if check.confirmed(matches: matches, elapsedMS: elapsed()) {
                audit.outcome = "confirmed"
                return true
            }
        } while elapsed() < 2100
        audit.outcome = audit.observed == nil ? "unverified" : "mismatch"
        return false
    }

    private func menuItems(_ name: String, in app: AXUIElement) -> [AXUIElement] {
        guard let menuBar = attribute(app, kAXMenuBarAttribute),
              CFGetTypeID(menuBar) == AXUIElementGetTypeID(),
              let menus = attribute(menuBar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement],
              let windowMenu = menus.first(where: { attribute($0, kAXTitleAttribute) as? String == name }),
              let menu = (attribute(windowMenu, kAXChildrenAttribute) as? [AXUIElement])?.first,
              let items = attribute(menu, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        return items
    }

    private func windowMenuItems(in app: AXUIElement) -> [(AXUIElement, String)] {
        let items = menuItems("Window", in: app)
        let titled = items.map { ($0, attribute($0, kAXTitleAttribute) as? String ?? "") }
        // VS Code appends Bring All to Front after its commands. AppKit appends window items after it.
        guard let boundary = titled.lastIndex(where: { $0.1 == "Bring All to Front" }) else { return [] }
        let trailing = titled.dropFirst(boundary + 1)
        let windowEntries = trailing.drop(while: { $0.1.isEmpty || $0.1 == "Arrange in Front" })
        return windowEntries.filter { !$0.1.isEmpty }
    }

    func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success ? value : nil
    }

    private func workspaceFiles(for editor: NSRunningApplication) -> WorkspaceFiles? {
        guard let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let product = editor.bundleIdentifier == "com.microsoft.VSCodeInsiders" ? "Code - Insiders" : "Code"
        let now = Date()
        if let cached = workspaceIndexes[product], now.timeIntervalSince(cached.refreshed) < 5 {
            return cached.files
        }
        let files = WorkspaceFiles(supportDirectory: directory.appendingPathComponent(product, isDirectory: true))
        workspaceIndexes[product] = (now, files)
        return files
    }

    private func windowFrame(_ window: AXUIElement) -> CGRect? {
        guard let position = attribute(window, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let dimensions = attribute(window, kAXSizeAttribute), CFGetTypeID(dimensions) == AXValueGetTypeID() else {
            return nil
        }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(dimensions as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func projectTitle(from title: String) -> String {
        // VS Code puts the workspace immediately after the active editor in its default macOS title.
        let parts = title.components(separatedBy: " — ")
        return parts.count > 1 && !parts[1].hasPrefix("Visual Studio Code") ? parts[1] : parts[0]
    }
}

extension CodeWindows {
    func rename(_ window: CodeWindow) {
        let alert = NSAlert()
        alert.messageText = "Rename in Overlay"
        alert.informativeText = window.workspaceFile == nil
            ? "The workspace file couldn’t be identified. This name lasts only for this window in the current overlay session."
            : "The overlay will remember this name. The workspace in VS Code stays untitled."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "Display name"
        field.stringValue = window.alias ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.window.level = .modalPanel
        NSApp.activate()
        while alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                setAlias(name, for: window)
                return
            }
            alert.informativeText = "Enter a display name or choose Cancel."
        }
    }

    func setAlias(_ name: String?, for window: CodeWindow) {
        aliases.set(name, file: window.workspaceFile, id: window.id)
        refresh()
    }

    func saveWorkspace(_ selected: CodeWindow) async {
        refresh()
        guard let window = windows.first(where: { $0.id == selected.id }),
              window.project == selected.project, window.workspaceFile == selected.workspaceFile else {
            showSaveHelp()
            return
        }
        guard await activate(window, source: "saveWorkspace") else { return }
        let app = AXUIElementCreateApplication(window.application.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        // Switching Spaces and restoring minimized windows can delay focus.
        for _ in 0..<20 {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            guard window.application.isActive,
                  let focused = attribute(app, kAXFocusedWindowAttribute),
                  CFGetTypeID(focused) == AXUIElementGetTypeID(),
                  let title = attribute(focused as! AXUIElement, kAXTitleAttribute) as? String,
                  Self.projectTitle(from: title) == window.project else { continue }
            switch window.target {
            case .window(let target):
                guard CFEqual(target, focused) else { continue }
            case .menuItem:
                guard title == window.title,
                      windows.filter({ $0.application == window.application && $0.title == title }).count == 1
                else { continue }
            }
            let command = menuItems("File", in: app).first { item in
                guard let label = attribute(item, kAXTitleAttribute) as? String else { return false }
                return label == "Save Workspace As..." || label == "Save Workspace As…"
            }
            guard let command, window.application.isActive,
                  let current = attribute(app, kAXFocusedWindowAttribute), CFEqual(current, focused),
                  AXUIElementPerformAction(command, kAXPressAction as CFString) == .success else { break }
            workspaceIndexes.removeAll()
            return
        }
        showSaveHelp()
    }

    private func showSaveHelp() {
        let alert = NSAlert()
        alert.messageText = "Couldn’t open Save Workspace As"
        alert.informativeText = "Select the intended VS Code window and choose File → Save Workspace As…"
        alert.window.level = .modalPanel
        NSApp.activate()
        alert.runModal()
    }
}
