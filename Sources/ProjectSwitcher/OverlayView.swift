import AppKit
import SwiftUI

@Observable
final class OverlayLayout {
    static let contentInset: CGFloat = 5
    var minimized = false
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
    @State private var settingsOpen = false
    @AppStorage("showWorkspaceFolders") private var showFolders = true
    @AppStorage("showMinimizedWindows") private var showMinimized = true
    @AppStorage(SwitchAudit.enabledKey) private var recordSwitches = true
    let closeOverlay: () -> Void
    let resetPositions: () -> Void

    private var listedWindows: [CodeWindow] {
        projects.windows.filter { showMinimized || !$0.isMinimized }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Overlay settings").font(.headline)
                Spacer()
                Button("Done") { settingsOpen = false }
            }
            Toggle("Show workspace folders", isOn: $showFolders)
            Toggle("Show minimized windows", isOn: $showMinimized)
            Divider()
            Toggle("Record workspace switches", isOn: $recordSwitches)
            Text("Saves project names and switch results on this Mac. Turning this off keeps existing records.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            AuditSummaryView()
            Divider()
            Button(action: resetPositions) {
                Label("Reset Overlay Positions", systemImage: "arrow.counterclockwise")
            }
        }
        .font(.system(size: 12))
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private let accent = Color(red: 0.29, green: 0.73, blue: 1)

    var body: some View {
        Group {
            if layout.minimized {
                Button {
                    layout.minimized = false
                } label: {
                    Image(systemName: "rectangle.3.group.fill")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(accent)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay {
                    DragHandle(onStart: onDragStart, onMove: onDrag, onEnd: onDragEnd) {
                        layout.minimized = false
                    }
                    .accessibilityHidden(true)
                }
                .help("Drag to move • Click to restore VS Code Projects")
                .accessibilityLabel("Restore VS Code Projects")
            } else {
                panel
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.18)))
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: true, vertical: true)
        .onGeometryChange(for: CGSize.self, of: { $0.size }, action: onResize)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 3) {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.3.group")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                    Text("VS Code Projects")
                        .font(.system(size: 13, weight: .semibold))
                        .fixedSize(horizontal: true, vertical: true)
                }
                .frame(height: 30)
                .overlay {
                    DragHandle(onStart: onDragStart, onMove: onDrag, onEnd: onDragEnd)
                }
                Button {
                    settingsOpen.toggle()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(settingsOpen ? accent : Color.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Overlay settings")
                .accessibilityLabel("Overlay settings")
                .accessibilityValue(settingsOpen ? "Open" : "Closed")
                DragHandle(onStart: onDragStart, onMove: onDrag, onEnd: onDragEnd)
                    .frame(minWidth: 4, maxWidth: .infinity)
                Button {
                    if settingsOpen {
                        settingsOpen = false
                        collapsed = true
                    } else {
                        collapsed.toggle()
                    }
                } label: {
                    Image(systemName: collapsed && !settingsOpen ? "chevron.down" : "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 28, height: 25)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(collapsed && !settingsOpen ? "Expand project list" : "Collapse project list")
                .accessibilityLabel(collapsed && !settingsOpen ? "Expand project list" : "Collapse project list")
                Button {
                    layout.minimized = true
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.yellow)
                        .frame(width: 21, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Minimize to a floating icon")
                .accessibilityLabel("Minimize overlay")
                Button(action: closeOverlay) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.red)
                        .frame(width: 21, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close this overlay. Reopen it from the menu bar.")
                .accessibilityLabel("Close overlay")
            }
            .padding(.trailing, 8)
            .padding(.top, 15)
            .padding(.leading, 10)

            if settingsOpen {
                Divider()
                settings
            } else if !collapsed {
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
                } else if listedWindows.isEmpty {
                    Text("All windows are minimized. Show them in settings.")
                        .font(.caption)
                        .padding(6)
                } else {
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(listedWindows) { window in
                                ProjectRow(window: window, otherProfile: window.customProfile || projects.namedProfiles.contains(window.id), activityDetails: projects.activityDetails[window.id], codexStatus: projects.codexStatuses[window.id], accent: WorkspaceAccent.color(window.project), showFolders: showFolders) { Task { await projects.activate(window, source: "overlay") } }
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
                    .frame(height: min(layout.listHeightLimit, listedWindows.reduce(-2) { $0 + ProjectRow.height(for: $1, showFolders: showFolders) + 2 }))
                    if let message = projects.switchError {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                    }
                }
            }
        }
        .padding(OverlayLayout.contentInset)
        .frame(width: 290, alignment: .leading)
    }
}

private struct DragHandle: NSViewRepresentable {
    let onStart: () -> Void
    let onMove: () -> Void
    let onEnd: () -> Void
    var onClick: (() -> Void)? = nil

    func makeNSView(context: Context) -> OverlayDragView {
        let view = OverlayDragView()
        view.toolTip = onClick == nil ? "Drag to move the overlay" : "Drag to move • Click to restore VS Code Projects"
        return view
    }

    func updateNSView(_ view: OverlayDragView, context: Context) {
        view.onStart = onStart
        view.onMove = onMove
        view.onEnd = onEnd
        view.onClick = onClick
    }
}

final class OverlayDragView: NSView {
    var onStart: (() -> Void)?
    var onMove: (() -> Void)?
    var onEnd: (() -> Void)?
    var onClick: (() -> Void)?
    private var clickOrigin: CGPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {
        clickOrigin = onClick == nil ? nil : NSEvent.mouseLocation
        onStart?()
    }

    override func mouseDragged(with event: NSEvent) {
        if let origin = clickOrigin {
            // Measure in screen coordinates because the panel moves under the pointer.
            let point = NSEvent.mouseLocation
            guard hypot(point.x - origin.x, point.y - origin.y) >= 4 else { return }
            clickOrigin = nil
        }
        onMove?()
    }

    override func mouseUp(with event: NSEvent) {
        let clicked = clickOrigin != nil && bounds.contains(convert(event.locationInWindow, from: nil))
        clickOrigin = nil
        onEnd?()
        if clicked { onClick?() }
    }
}

private struct ProjectRow: View {
    let window: CodeWindow
    let otherProfile: Bool
    private func activityLabel(_ status: String) -> String {
        guard let activityDetails else { return status }
        let lines = activityDetails.components(separatedBy: "\n")
        if lines.count > 1 { return status + " · " + String(lines.count) + " sources" }
        let name = activityDetails.components(separatedBy: " · ")[0].components(separatedBy: " (")[0]
        return String(name.prefix(12)) + " · " + status
    }

    let activityDetails: String?
    let codexStatus: String?
    let accent: Color
    let showFolders: Bool
    let activate: () -> Void
    @State private var hovered = false

    static func height(for window: CodeWindow, showFolders: Bool) -> CGFloat {
        40 + 16 * CGFloat(showFolders ? window.rootFolders.count : 0)
    }

    var body: some View {
        Button(action: activate) {
            HStack(spacing: 9) {
                Image(systemName: window.isMinimized ? "minus.square" : "folder")
                    .font(.system(size: 13))
                    .foregroundStyle(accent)
                    .frame(width: 17)
                VStack(alignment: .leading, spacing: 2) {
                    Text(window.displayName)
                        .font(.system(size: 12, weight: window.isActive ? .semibold : .medium))
                    ForEach(0..<(showFolders ? window.rootFolders.count : 0), id: \.self) { index in
                        Label(window.rootFolders[index], systemImage: "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if otherProfile {
                    Label("Other profile", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.orange)
                        .fixedSize()
                        .help("This window uses a separate VS Code profile or extension directory. Enable Workspace Switcher there for AI task status.")
                }
                if let codexStatus {
                    Label(activityLabel(codexStatus), systemImage: codexStatus == "Waiting for input" ? "questionmark.bubble.fill" : "terminal")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(codexStatus == "Done" ? Color.green : codexStatus == "Error" ? .red : codexStatus == "Waiting for input" ? .orange : .primary)
                        .fixedSize()
                        .help(activityDetails ?? ("AI activity · " + codexStatus))
                }
                if window.isActive {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(accent).font(.system(size: 13))
                }
            }
            .padding(.horizontal, 8)
            .frame(height: Self.height(for: window, showFolders: showFolders))
            .background(
                window.isActive ? accent.opacity(0.22) : .white.opacity(hovered ? 0.10 : 0),
                in: RoundedRectangle(cornerRadius: 7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(([window.displayName] + (otherProfile ? ["Other VS Code profile"] : []) + window.rootFolders).joined(separator: "\n"))
        .accessibilityLabel(([window.displayName] + (otherProfile ? ["Other VS Code profile"] : []) + window.rootFolders).joined(separator: ", "))
        .accessibilityValue(window.isActive ? "Active window" : window.isMinimized ? "Minimized" : "")
    }
}

private struct AuditSummaryView: View {
    @State private var summary: SwitchSummary?
    @State private var revision = 0
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let summary {
                HStack {
                    Text("Switch accuracy").fontWeight(.semibold)
                    Spacer()
                    Text(summary.accuracy?.formatted(.percent.precision(.fractionLength(0...1))) ?? "—")
                        .font(.title2.bold()).monospacedDigit()
                }
                if let accuracy = summary.accuracy {
                    ProgressView(value: accuracy).tint(.cyan)
                    Text("\(summary.confirmed) of \(summary.observed) confirmed · \(summary.mismatches) mismatched")
                } else {
                    Text("No switches with known results yet.")
                }
                Text("All retained records · \(summary.excluded) excluded")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .help("Only confirmed switches and mismatches count toward accuracy.")
                if summary.blocked > 0 {
                    Text("Blocked before switching: \(summary.blocked) of \(summary.excluded) excluded")
                        .font(.caption)
                }
                if summary.incomplete {
                    Text("Some records could not be read.").foregroundStyle(.orange)
                }
                if !summary.recent.isEmpty {
                    DisclosureGroup("Recent mismatches", isExpanded: $expanded) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(summary.recent.indices, id: \.self) { i in
                                    let event = summary.recent[i]
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(event.time, format: .dateTime.month().day().hour().minute().second())
                                            .foregroundStyle(.secondary)
                                        Text(event.requested)
                                        Text("→ \(event.observed ?? "Unknown")").foregroundStyle(.orange)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.caption)
                        .frame(height: min(140, CGFloat(summary.recent.count) * 58))
                    }
                }
            } else {
                Text("Loading switch accuracy…")
            }
        }
        .padding(10)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        .onReceive(NotificationCenter.default.publisher(for: SwitchAudit.didRecord)) { _ in revision += 1 }
        .task(id: revision) {
            let reader = Task.detached(priority: .utility) { SwitchSummary.read() }
            let result = await withTaskCancellationHandler { await reader.value } onCancel: { reader.cancel() }
            if !Task.isCancelled { summary = result }
        }
    }
}
