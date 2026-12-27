import AppKit

/// A press outside a panel usually closes it, unless it starts the drag of a file towards it.
public enum OutsidePress {
    public static var isUnderWay: Bool { NSEvent.pressedMouseButtons & 1 != 0 }

    /// Waits for the release; true when a file was let go inside `frame`.
    public static func bringsFile(into frame: () -> CGRect) async -> Bool {
        let drags = NSPasteboard(name: .drag), before = drags.changeCount
        while isUnderWay { try? await Task.sleep(for: .milliseconds(40)) }
        return drags.changeCount != before && drags.types?.contains(.fileURL) == true && frame().contains(NSEvent.mouseLocation)
    }
}
