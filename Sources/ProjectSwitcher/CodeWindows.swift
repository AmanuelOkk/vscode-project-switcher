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
    let title: String
    let project: String
    let rootFolders: [String]
    let isActive: Bool
    let isMinimized: Bool

    static func == (left: Self, right: Self) -> Bool {
        left.id == right.id && left.target == right.target && left.title == right.title
            && left.project == right.project && left.rootFolders == right.rootFolders
            && left.isActive == right.isActive && left.isMinimized == right.isMinimized
    }
}

@MainActor
final class CodeWindows: ObservableObject {
    @Published private(set) var windows: [CodeWindow] = []
    @Published private(set) var hasPermission = false
    @Published private(set) var editorIsRunning = false
    @Published private(set) var switchFailed = false

    private static let bundleIDs: Set<String> = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]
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
            let previousByTitle = Dictionary(grouping: previous, by: \.title)
            let titleCounts = Dictionary(titled.map { ($0.title, 1) }, uniquingKeysWith: +)
            return titled.enumerated().map { index, entry in
                let original = previous.first { $0.target == entry.target }
                    ?? (titleCounts[entry.title] == 1 && previousByTitle[entry.title]?.count == 1
                        ? previousByTitle[entry.title]?.first : nil)
                let peers = grouped[WorkspaceFiles.titleKey(entry.project)] ?? [index]
                let roots = files?.folders(for: entry.project, frame: frames[index], among: peers.map { frames[$0] }) ?? []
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
                    id: original?.id ?? UUID(),
                    target: entry.target,
                    application: editor,
                    title: entry.title,
                    project: entry.project,
                    rootFolders: roots,
                    isActive: isActive,
                    isMinimized: isMinimized
                )
            }
        }.sorted { left, right in
            let byProject = left.project.localizedStandardCompare(right.project)
            return byProject == .orderedSame ? left.id.uuidString < right.id.uuidString : byProject == .orderedAscending
        }
        if windows != updated { windows = updated }
    }

    func activate(_ window: CodeWindow) {
        guard AXIsProcessTrusted(), !window.application.isTerminated else {
            switchFailed = true
            refresh()
            return
        }
        switch window.target {
        case .window(let element):
            if attribute(element, kAXMinimizedAttribute) as? Bool == true {
                AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            window.application.unhide()
            window.application.activate()
            let raised = AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            let becameMain = AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            switchFailed = raised != .success && becameMain != .success
        case .menuItem(let item):
            window.application.unhide()
            window.application.activate()
            switchFailed = AXUIElementPerformAction(item, kAXPressAction as CFString) != .success
        }
        refresh()
    }

    private func windowMenuItems(in app: AXUIElement) -> [(AXUIElement, String)] {
        guard let menuBar = attribute(app, kAXMenuBarAttribute),
              CFGetTypeID(menuBar) == AXUIElementGetTypeID(),
              let menus = attribute(menuBar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement],
              let windowMenu = menus.first(where: { attribute($0, kAXTitleAttribute) as? String == "Window" }),
              let menu = (attribute(windowMenu, kAXChildrenAttribute) as? [AXUIElement])?.first,
              let items = attribute(menu, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        let titled = items.map { ($0, attribute($0, kAXTitleAttribute) as? String ?? "") }
        // VS Code appends Bring All to Front after its commands. AppKit appends window items after it.
        guard let boundary = titled.lastIndex(where: { $0.1 == "Bring All to Front" }) else { return [] }
        let trailing = titled.dropFirst(boundary + 1)
        let windowEntries = trailing.drop(while: { $0.1.isEmpty || $0.1 == "Arrange in Front" })
        return windowEntries.filter { !$0.1.isEmpty }
    }

    private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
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
