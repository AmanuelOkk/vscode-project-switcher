import AppKit
@preconcurrency import ApplicationServices

extension CodeWindows {
    // Target the editable web content directly. Never type into the active app,
    // send global keystrokes or replace a user's existing draft.
    private func composer(in window: CodeWindow) -> (AXUIElement, AXUIElement)? {
        guard window.application.isActive, case .window(let expected) = window.target else { return nil }
        let app = AXUIElementCreateApplication(window.application.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let current = attribute(app, kAXFocusedWindowAttribute), CFEqual(current, expected),
              let focused = attribute(app, kAXFocusedUIElementAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let field = focused as! AXUIElement
        guard attribute(field, kAXRoleAttribute) as? String == kAXTextAreaRole else { return nil }
        var node = field
        var web: AXUIElement?
        for _ in 0..<32 {
            let role = attribute(node, kAXRoleAttribute) as? String
            if role == "AXWebArea", web == nil { web = node }
            if let web {
                let labels = [kAXTitleAttribute, kAXDescriptionAttribute].compactMap {
                    attribute(node, $0) as? String
                }
                if labels.contains(where: { ["Codex", "Codex (Webview)", "Webview: Codex"].contains($0) }) {
                    return (field, web)
                }
            }
            guard role != kAXWindowRole, let parent = attribute(node, kAXParentAttribute),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            node = parent as! AXUIElement
        }
        return nil
    }

    private func sendButton(in web: AXUIElement) -> AXUIElement? {
        var nodes = [web]
        var found: AXUIElement?
        for _ in 0..<250 {
            guard let node = nodes.popLast() else { return found }
            if attribute(node, kAXRoleAttribute) as? String == kAXButtonRole {
                let label = (attribute(node, kAXDescriptionAttribute) as? String)
                    ?? (attribute(node, kAXTitleAttribute) as? String)
                if label == "Send" || label == "Send message" {
                    guard found == nil, attribute(node, kAXEnabledAttribute) as? Bool == true else { return nil }
                    found = node
                }
            } else if let children = attribute(node, kAXChildrenAttribute) as? [AXUIElement] {
                nodes.append(contentsOf: children)
            }
        }
        return nil
    }

    func fillCodexComposer(id: UUID, prompt: String, autoSend: Bool) async -> String {
        refresh()
        guard let window = windows.first(where: { $0.id == id && $0.isActive && !$0.isMinimized }) else { return "unavailable" }
        // Electron can expose native windows while its web content remains hidden.
        // Request the renderer tree once and allow it to populate asynchronously.
        let app = AXUIElementCreateApplication(window.application.processIdentifier)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        let deadline = ContinuousClock.now + .seconds(7)
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
            guard window.application.isActive else { break }
            guard let (field, web) = composer(in: window) else { continue }
            guard let value = attribute(field, kAXValueAttribute) as? String, value.isEmpty else { continue }
            if AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString,
                                             prompt as CFString) != .success {
                guard attribute(field, kAXValueAttribute) as? String == "",
                      AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString,
                                                   prompt as CFString) == .success else { break }
            }
            try? await Task.sleep(for: .milliseconds(450))
            guard let text = attribute(field, kAXValueAttribute) as? String, text == prompt else { return "unverified" }
            guard autoSend, window.rootFolders.count <= 1 else { return "draft" }
            // The webview enables Send after processing the edit. Never repeat the edit or press.
            while ContinuousClock.now < deadline {
                guard let button = sendButton(in: web) else {
                    try? await Task.sleep(for: .milliseconds(150))
                    continue
                }
                guard let (current, _) = composer(in: window), CFEqual(current, field),
                      attribute(current, kAXValueAttribute) as? String == prompt,
                      AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { return "draft" }
                return "sent"
            }
            return "draft"
        }
        return "unavailable"
    }
}
