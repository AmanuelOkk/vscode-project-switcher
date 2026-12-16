import AppKit
import SwiftUI

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class OverlayWindow {
    private let layout = OverlayLayout()
    private let panel = OverlayPanel(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )
    private var screen: NSScreen
    private var offset: CGPoint?
    private let savePosition: (CGPoint) -> Void
    private var edgeSizes: [NSLayoutConstraint] = []
    private var contentSize: CGSize?
    private var dragStart: (mouse: CGPoint, origin: CGPoint)?

    init(screen: NSScreen, projects: CodeWindows, offset: CGPoint?,
         resetPositions: @escaping () -> Void, savePosition: @escaping (CGPoint) -> Void) {
        self.screen = screen
        self.offset = offset
        self.savePosition = savePosition
        panel.title = "VS Code Projects"
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: OverlayView(
            projects: projects,
            layout: layout,
            onResize: { [weak self] size in
                guard let self, size.width > 0, size.height > 0, contentSize != size else { return }
                contentSize = size
                Task { @MainActor [weak self] in self?.placePanel() }
            },
            onDragStart: { [weak self] in self?.beginDrag() },
            onDrag: { [weak self] in self?.moveOverlay() },
            onDragEnd: { [weak self] in self?.finishDrag() },
            closeOverlay: { [weak self] in self?.hide() },
            resetPositions: resetPositions
        ))
        host.sizingOptions = [.intrinsicContentSize]
        let backdrop = NSVisualEffectView()
        backdrop.material = .hudWindow
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.appearance = NSAppearance(named: .darkAqua)
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = 14
        backdrop.layer?.masksToBounds = true
        host.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            host.topAnchor.constraint(equalTo: backdrop.topAnchor),
        ])
        addEdgeDragHandles(to: backdrop, above: host)
        panel.contentView = backdrop
    }

    private func addEdgeDragHandles(to backdrop: NSView, above host: NSView) {
        let edgeThickness: CGFloat = 12
        func handle() -> OverlayDragView {
            let view = OverlayDragView()
            view.translatesAutoresizingMaskIntoConstraints = false
            view.onStart = { [weak self] in self?.beginDrag() }
            view.onMove = { [weak self] in self?.moveOverlay() }
            view.onEnd = { [weak self] in self?.finishDrag() }
            backdrop.addSubview(view, positioned: .above, relativeTo: host)
            return view
        }

        let top = handle()
        let bottom = handle()
        let left = handle()
        let right = handle()
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: backdrop.topAnchor),
            bottom.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor),
            left.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            right.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
        ])
        for edge in [top, bottom] {
            edgeSizes.append(edge.heightAnchor.constraint(equalToConstant: edgeThickness))
            NSLayoutConstraint.activate([
                edge.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
                edge.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            ])
        }
        for edge in [left, right] {
            edgeSizes.append(edge.widthAnchor.constraint(equalToConstant: edgeThickness))
            NSLayoutConstraint.activate([
                edge.topAnchor.constraint(equalTo: top.bottomAnchor),
                edge.bottomAnchor.constraint(equalTo: bottom.topAnchor),
            ])
        }
        NSLayoutConstraint.activate(edgeSizes)
    }

    func updateScreen(_ screen: NSScreen) {
        self.screen = screen
        placePanel()
    }

    var isVisible: Bool { panel.isVisible }
    var needsRestore: Bool { !isVisible || layout.minimized }

    func show() {
        layout.minimized = false
        placePanel()
        panel.orderFrontRegardless()
    }

    func hide() {
        dragStart = nil
        panel.orderOut(nil)
    }

    func close() {
        panel.close()
    }

    func resetPosition() {
        offset = nil
        placePanel()
    }

    private func beginDrag() {
        dragStart = (NSEvent.mouseLocation, panel.frame.origin)
    }

    private func moveOverlay() {
        guard let start = dragStart else { return }
        let mouse = NSEvent.mouseLocation
        let origin = CGPoint(x: start.origin.x + mouse.x - start.mouse.x,
                             y: start.origin.y + mouse.y - start.mouse.y)
        let proposed = CGRect(origin: origin, size: panel.frame.size)
        panel.setFrameOrigin(OverlayPlacement.clamp(proposed, to: screen.visibleFrame).origin)
    }

    private func finishDrag() {
        guard let start = dragStart else { return }
        dragStart = nil
        if panel.frame.origin != start.origin {
            let position = OverlayPlacement.offset(of: panel.frame, on: screen.visibleFrame)
            offset = position
            savePosition(position)
        }
        placePanel()
    }

    private func placePanel() {
        guard dragStart == nil, let host = panel.contentView else { return }
        for edge in edgeSizes { edge.constant = layout.minimized ? 0 : 12 }
        let display = screen.visibleFrame
        let position = offset ?? OverlayPlacement.defaultOffset
        let size = contentSize ?? host.fittingSize
        let listHeight = OverlayPlacement.listHeight(on: display, offset: position)
        if layout.listHeightLimit != listHeight { layout.listHeightLimit = listHeight }
        let frame = OverlayPlacement.frame(on: display, offset: position, size: size)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }
}
