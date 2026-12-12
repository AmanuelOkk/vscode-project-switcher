import CoreGraphics

enum OverlayPlacement {
    static let defaultOffset = CGPoint(x: 12, y: 18)

    static func frame(on display: CGRect, offset: CGPoint, size: CGSize) -> CGRect {
        let anchor = CGPoint(x: display.minX + offset.x, y: display.maxY - offset.y)
        return clamp(CGRect(x: anchor.x, y: anchor.y - size.height, width: size.width, height: size.height), to: display)
    }

    static func clamp(_ frame: CGRect, to display: CGRect) -> CGRect {
        let x = max(display.minX, min(frame.minX, display.maxX - frame.width))
        let y = max(display.minY, min(frame.minY, display.maxY - frame.height))
        return CGRect(origin: CGPoint(x: x, y: y), size: frame.size)
    }

    static func offset(of frame: CGRect, on display: CGRect) -> CGPoint {
        CGPoint(x: frame.minX - display.minX, y: display.maxY - frame.maxY)
    }

    static func listHeight(on display: CGRect, offset: CGPoint) -> CGFloat {
        max(120, display.height - max(0, offset.y) - 112)
    }
}
