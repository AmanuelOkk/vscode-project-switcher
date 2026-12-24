import SwiftUI

enum WorkspaceAccent {
    // Keep the order and hash in sync with extension/workspaces.js.
    static func color(_ project: String) -> Color {
        let palette: [Color] = [.cyan, .green, .purple, .orange, .yellow, .red]
        let key = WorkspaceFiles.titleKey(project).precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hash = key.unicodeScalars.reduce(UInt32(0)) { ($0 &* 31) &+ $1.value }
        return palette[Int(hash) % palette.count]
    }
}
