import AppKit
import CoreGraphics

@main
@MainActor
enum ProjectSwitcher {
    static func main() {
        let application = NSApplication.shared
        let delegate = OverlayController()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
private final class OverlayController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let projects = CodeWindows()
    private let codexTasks = CodexTasks()
    private var nextStatusCheck = Date.distantPast

    private func refreshTasks() {
        guard !projects.windows.isEmpty, Date() >= nextStatusCheck else { return }
        nextStatusCheck = .distantFuture
        let names = Dictionary(projects.windows.map { ($0.id, $0.project) }, uniquingKeysWith: { first, _ in first })
        Task {
            let statuses = await codexTasks.read(names)
            let details = await codexTasks.details
            if projects.activityDetails != details { projects.activityDetails = details }
            let profiles = await codexTasks.namedProfiles
            if profiles != projects.namedProfiles { projects.namedProfiles = profiles }
            if projects.codexStatuses != statuses { projects.codexStatuses = statuses }
            nextStatusCheck = Date().addingTimeInterval(2.5)
        }
    }
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let positionsKey = "overlayPositionsByDisplay"
    private let legacyPositionKey = "overlayTopLeft"
    private var positions: [String: [Double]] = [:]
    private var overlays: [String: OverlayWindow] = [:]
    private var overlaysVisible = true
    private var refreshTimer: Timer?
    private lazy var bridge = CompanionBridge { [weak self] request in
        await self?.handleCompanionRequest(request) ?? .init(error: "The overlay is closing.")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        positions = UserDefaults.standard.dictionary(forKey: positionsKey) as? [String: [Double]] ?? [:]

        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: "VS Code Projects")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.button?.toolTip = "VS Code Projects"
        let toggle = menu.addItem(withTitle: "Show Overlays", action: #selector(toggleOverlay), keyEquivalent: "")
        toggle.target = self
        let reset = menu.addItem(withTitle: "Reset Overlay Positions", action: #selector(resetPosition), keyEquivalent: "")
        reset.target = self
        let logs = menu.addItem(withTitle: "Open Switch Audit Folder", action: #selector(openAudit), keyEquivalent: "")
        logs.target = self
        let reports = menu.addItem(withTitle: "Offer Crash Reports on Launch", action: #selector(toggleReports), keyEquivalent: "")
        reports.target = self
        reports.state = UserDefaults.standard.bool(forKey: CrashReport.enabledKey) ? .on : .off
        let review = menu.addItem(withTitle: "Review Latest Crash Report…", action: #selector(reviewCrash), keyEquivalent: "")
        review.target = self
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "Quit Project Switcher", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        statusItem.menu = menu

        projects.refresh()
        syncDisplays()
        bridge.start()
        let timer = Timer(timeInterval: 1, target: self, selector: #selector(updateOverlay), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
        if UserDefaults.standard.bool(forKey: CrashReport.enabledKey) {
            checkCrashReports(automatic: true)
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        syncDisplays()
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTimer?.invalidate()
        bridge.stop()
    }

    private let reviewedKey = "lastCrashReportDate"

    @objc private func toggleReports(_ item: NSMenuItem) {
        let enabled = item.state != .on
        if enabled { UserDefaults.standard.set(Date(), forKey: reviewedKey) }
        UserDefaults.standard.set(enabled, forKey: CrashReport.enabledKey)
        item.state = enabled ? .on : .off
    }

    @objc private func reviewCrash() {
        checkCrashReports(automatic: false)
    }

    private func checkCrashReports(automatic: Bool) {
        let defaults = UserDefaults.standard
        let cutoff = automatic ? (defaults.object(forKey: reviewedKey) as? Date ?? Date()) : Date.distantPast
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")
        Task {
            let result = await Task.detached(priority: .utility) {
                Result { try CrashReport.latest(in: folder, after: cutoff) }
            }.value
            if automatic && !defaults.bool(forKey: CrashReport.enabledKey) { return }
            let alert = NSAlert()
            guard let report = try? result.get() else {
                if automatic { return }
                alert.messageText = "No Project Switcher crash report available"
                alert.informativeText = "No readable macOS crash report was found. Normal quits and failed updates may leave no crash report."
                alert.runModal()
                return
            }
            defaults.set(report.date, forKey: reviewedKey)
            alert.messageText = "Review Project Switcher crash"
            alert.informativeText = report.text + "\n\nCopy this summary to the clipboard and open GitHub? Paste it into a new issue to share it publicly. Nothing is submitted automatically."
            alert.addButton(withTitle: "Dismiss")
            alert.addButton(withTitle: "Copy & Open GitHub")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(report.text, forType: .string)
            NSWorkspace.shared.open(URL(string: "https://github.com/AmanuelOkk/vscode-project-switcher/issues/new")!)
        }
    }

    @objc private func openAudit() {
        try? FileManager.default.createDirectory(at: SwitchAudit.directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        NSWorkspace.shared.open(SwitchAudit.directory)
    }

    @objc private func updateOverlay() {
        if overlaysVisible, overlays.values.contains(where: \.isVisible) { projects.refresh() }
        refreshTasks()
    }

    private var canRestore: Bool {
        !overlaysVisible || overlays.values.contains(where: \.needsRestore)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.items.first?.title = canRestore ? "Show Overlays" : "Hide Overlays"
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showOverlay()
        return true
    }

    @objc private func toggleOverlay() {
        if !canRestore {
            overlaysVisible = false
            overlays.values.forEach { $0.hide() }
        } else {
            showOverlay()
        }
    }

    private func showOverlay() {
        overlaysVisible = true
        projects.refresh()
        overlays.values.forEach { $0.show() }
    }

    private func syncDisplays() {
        let screens = NSScreen.screens.compactMap { screen in
            Self.displayKey(for: screen).map { (key: $0, screen: screen) }
        }
        migrateLegacyPosition(in: screens)
        let connectedKeys = Set(screens.map(\.key))
        for disconnected in Set(overlays.keys).subtracting(connectedKeys) {
            overlays.removeValue(forKey: disconnected)?.close()
        }
        for (key, screen) in screens {
            if let overlay = overlays[key] {
                overlay.updateScreen(screen)
            } else {
                let overlay = OverlayWindow(
                    screen: screen, projects: projects, offset: Self.point(positions[key]),
                    resetPositions: { [weak self] in self?.resetPosition() }
                ) { [weak self] offset in
                    self?.save(offset, for: key)
                }
                overlays[key] = overlay
                if overlaysVisible { overlay.show() }
            }
        }
    }

    private func migrateLegacyPosition(in screens: [(key: String, screen: NSScreen)]) {
        let defaults = UserDefaults.standard
        guard let point = Self.point(defaults.array(forKey: legacyPositionKey) as? [Double]),
              let display = screens.first(where: { $0.screen.frame.contains(CGPoint(x: point.x, y: point.y - 1)) }) else { return }
        if positions[display.key] == nil {
            let frame = CGRect(origin: point, size: .zero)
            save(OverlayPlacement.offset(of: frame, on: display.screen.visibleFrame), for: display.key)
        }
        defaults.removeObject(forKey: legacyPositionKey)
    }

    private func save(_ position: CGPoint, for key: String) {
        positions[key] = [position.x, position.y]
        UserDefaults.standard.set(positions, forKey: positionsKey)
    }

    @objc private func resetPosition() {
        positions = [:]
        UserDefaults.standard.removeObject(forKey: positionsKey)
        UserDefaults.standard.removeObject(forKey: legacyPositionKey)
        overlays.values.forEach { $0.resetPosition() }
    }

    private static func point(_ coordinates: [Double]?) -> CGPoint? {
        guard let coordinates, coordinates.count == 2, coordinates.allSatisfy(\.isFinite) else { return nil }
        return CGPoint(x: coordinates[0], y: coordinates[1])
    }

    private static func displayKey(for screen: NSScreen) -> String? {
        guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
            return nil
        }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return String(displayID)
        }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private func handleCompanionRequest(_ request: CompanionRequest) async -> CompanionResponse {
        if request.action == "toggle" {
            toggleOverlay()
            return .init()
        }
        if request.action == "show" {
            showOverlay()
            return .init()
        }
        if request.action == "codexComposer", let id = request.id,
           let prompt = request.prompt, !prompt.isEmpty {
            return .init(handoff: await projects.fillCodexComposer(id: id, prompt: prompt, autoSend: request.autoSend == true))
        }
        guard request.action == "list" || request.action == "focus" else {
            return .init(error: "Unknown companion command.")
        }
        let prior = projects.windows.first { $0.id == request.id }
        func logRejection(_ reason: String) {
            guard request.action == "focus", let id = request.id else { return }
            var audit = SwitchAudit(time: Date(), source: "extension", requested: prior?.project ?? "unknown", windowID: id)
            audit.outcome = reason
            audit.record()
        }
        projects.refresh()
        guard projects.hasPermission else {
            logRejection("no-permission")
            return .init(error: "Enable Accessibility in the VS Code Project Switcher desktop app.")
        }
        if request.action == "list" {
            refreshTasks()
            return .init(windows: projects.windows.map {
                .init(id: $0.id, project: $0.project, rootFolders: $0.rootFolders,
                      isActive: $0.isActive, isMinimized: $0.isMinimized, otherProfile: $0.customProfile || projects.namedProfiles.contains($0.id), activityDetails: projects.activityDetails[$0.id], codexStatus: projects.codexStatuses[$0.id])
            })
        }
        guard let window = projects.windows.first(where: { $0.id == request.id }) else {
            logRejection("stale-id")
            return .init(error: "That VS Code window is no longer open. Refresh and try again.")
        }
        let confirmed = await projects.activate(window, source: "extension")
        return confirmed ? .init() : .init(error: projects.switchError ?? "Switch superseded.")
    }
}
