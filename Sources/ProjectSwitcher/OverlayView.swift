import AppKit
import SwiftUI

@Observable
final class OverlayLayout {
    static let contentInset: CGFloat = 5
    var listHeightLimit: CGFloat = 292
}

struct OverlayView: View {
    @ObservedObject var projects: CodeWindows
    let layout: OverlayLayout
    let onResize: (CGSize) -> Void
    let onDragStart: () -> Void
    let onDrag: () -> Void
    let onDragEnd: () -> Void
    @State private var collapsed = false

    private let accent = Color(red: 0.29, green: 0.73, blue: 1)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.3.group")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                    Text("VS Code Projects")
                        .font(.system(size: 13, weight: .semibold))
                        .fixedSize(horizontal: true, vertical: true)
                    Spacer(minLength: 4)
                }
                .frame(height: 30)
                .overlay {
                    DragHandle(onStart: onDragStart, onMove: onDrag, onEnd: onDragEnd)
                }
                Button {
                    collapsed.toggle()
                } label: {
                    Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 28, height: 25)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(collapsed ? "Expand project list" : "Collapse project list")
                .accessibilityLabel(collapsed ? "Expand project list" : "Collapse project list")
            }
            .padding(.top, 15)
            .padding(.leading, 10)

            if !collapsed {
                Divider().overlay(.white.opacity(0.08))
                if !projects.hasPermission {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Allow Accessibility access to list and switch VS Code windows.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Enable Accessibility") { projects.requestAccess() }
                            .controlSize(.small)
                    }
                    .padding(6)
                } else if projects.windows.isEmpty {
                    Text(projects.editorIsRunning ? "No open VS Code windows." : "Open a project in VS Code.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(6)
                } else {
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(projects.windows) { window in
                                ProjectRow(window: window, accent: accent) { projects.activate(window) }
                                    .contextMenu {
                                        if WorkspaceFiles.isUntitled(window.project) {
                                            Button("Rename in Overlay…") { projects.rename(window) }
                                            Button("Save Workspace As…") {
                                                Task { await projects.saveWorkspace(window) }
                                            }
                                            Button("Reset Display Name") { projects.setAlias(nil, for: window) }
                                                .disabled(window.alias == nil)
                                        }
                                    }
                            }
                        }
                    }
                    .frame(height: min(layout.listHeightLimit, projects.windows.reduce(-2) { $0 + ProjectRow.height(for: $1) + 2 }))
                    if projects.switchFailed {
                        Text("Couldn’t switch windows. Try again.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                    }
                }
            }
        }
        .padding(OverlayLayout.contentInset)
        .frame(width: 290, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.18)))
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: true, vertical: true)
        .onGeometryChange(for: CGSize.self, of: { $0.size }, action: onResize)
    }
}

private struct DragHandle: NSViewRepresentable {
    let onStart: () -> Void
    let onMove: () -> Void
    let onEnd: () -> Void

    func makeNSView(context: Context) -> OverlayDragView {
        let view = OverlayDragView()
        view.toolTip = "Drag to move the overlay"
        return view
    }

    func updateNSView(_ view: OverlayDragView, context: Context) {
        view.onStart = onStart
        view.onMove = onMove
        view.onEnd = onEnd
    }
}

final class OverlayDragView: NSView {
    var onStart: (() -> Void)?
    var onMove: (() -> Void)?
    var onEnd: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { onStart?() }
    override func mouseDragged(with event: NSEvent) { onMove?() }
    override func mouseUp(with event: NSEvent) { onEnd?() }
}

private struct ProjectRow: View {
    let window: CodeWindow
    let accent: Color
    let activate: () -> Void
    @State private var hovered = false

    static func height(for window: CodeWindow) -> CGFloat {
        40 + 16 * CGFloat(window.rootFolders.count)
    }

    var body: some View {
        Button(action: activate) {
            HStack(spacing: 9) {
                Image(systemName: window.isMinimized ? "minus.square" : "folder")
                    .font(.system(size: 13))
                    .foregroundStyle(window.isActive ? accent : .secondary)
                    .frame(width: 17)
                VStack(alignment: .leading, spacing: 2) {
                    Text(window.displayName)
                        .font(.system(size: 12, weight: window.isActive ? .semibold : .medium))
                    ForEach(window.rootFolders.indices, id: \.self) { index in
                        Label(window.rootFolders[index], systemImage: "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if window.isActive {
                    Circle().fill(accent).frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: Self.height(for: window))
            .background(
                window.isActive ? accent.opacity(0.16) : .white.opacity(hovered ? 0.10 : 0),
                in: RoundedRectangle(cornerRadius: 7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(([window.displayName] + window.rootFolders).joined(separator: "\n"))
        .accessibilityLabel(([window.displayName] + window.rootFolders).joined(separator: ", "))
        .accessibilityValue(window.isActive ? "Active window" : window.isMinimized ? "Minimized" : "")
    }
}
