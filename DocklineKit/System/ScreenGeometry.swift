import AppKit

extension NSScreen {
    public static var underPointer: NSScreen? {
        screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main
    }
}

extension CGRect {
    /// Accessibility counts from the top of the primary screen, AppKit from its bottom.
    public var flippedFromAccessibility: CGRect {
        CGRect(x: minX, y: (NSScreen.screens.first?.frame.height ?? 0) - maxY, width: width, height: height)
    }

    /// The x that centres `width` on `midX`, kept `margin` inside this rect.
    public nonisolated func clampedX(centering width: CGFloat, on midX: CGFloat, margin: CGFloat = 8) -> CGFloat {
        min(max(midX - width / 2, minX + margin), maxX - margin - width)
    }
}
