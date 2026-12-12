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
private final class OverlayController: NSObject, NSApplicationDelegate {
    private let projects = CodeWindows()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let positionsKey = "overlayPositionsByDisplay"
    private let legacyPositionKey = "overlayTopLeft"
    private var positions: [String: [Double]] = [:]
    private var overlays: [String: OverlayWindow] = [:]
    private var overlaysVisible = true
    private var refreshTimer: Timer?
    private lazy var bridge = CompanionBridge { [weak self] request in
        self?.handleCompanionRequest(request) ?? .init(error: "The overlay is closing.")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        positions = UserDefaults.standard.dictionary(forKey: positionsKey) as? [String: [Double]] ?? [:]

        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: "VS Code Projects")
        let menu = NSMenu()
        let toggle = menu.addItem(withTitle: "Show or Hide Overlays", action: #selector(toggleOverlay), keyEquivalent: "")
        toggle.target = self
        let reset = menu.addItem(withTitle: "Reset Overlay Positions", action: #selector(resetPosition), keyEquivalent: "")
        reset.target = self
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
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        syncDisplays()
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTimer?.invalidate()
        bridge.stop()
    }

    @objc private func updateOverlay() {
        guard overlaysVisible else { return }
        projects.refresh()
    }

    @objc private func toggleOverlay() {
        if overlaysVisible {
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
                let overlay = OverlayWindow(screen: screen, projects: projects, offset: Self.point(positions[key])) { [weak self] offset in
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

    private func handleCompanionRequest(_ request: CompanionRequest) -> CompanionResponse {
        if request.action == "show" {
            showOverlay()
            return .init()
        }
        guard request.action == "list" || request.action == "focus" else {
            return .init(error: "Unknown companion command.")
        }
        projects.refresh()
        guard projects.hasPermission else {
            return .init(error: "Enable Accessibility in the VS Code Project Switcher desktop app.")
        }
        if request.action == "list" {
            return .init(windows: projects.windows.map {
                .init(id: $0.id, project: $0.project, rootFolders: $0.rootFolders,
                      isActive: $0.isActive, isMinimized: $0.isMinimized)
            })
        }
        guard let window = projects.windows.first(where: { $0.id == request.id }) else {
            return .init(error: "That VS Code window is no longer open. Refresh and try again.")
        }
        projects.activate(window)
        return projects.switchFailed ? .init(error: "Couldn’t switch to that VS Code window.") : .init()
    }
}
