import AppKit

/// A borderless, transparent window for content that draws its own glass and shadow; it never brings the app forward.
open class OverlayPanel: NSPanel {
    public init(level: NSWindow.Level, behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle],
         content: NSView? = nil) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        self.level = level
        collectionBehavior = behavior
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        if let content { contentView = content }
    }

    /// Leaves the screen, then lets go of the content so nothing keeps running in a window nobody sees: on a later turn,
    /// as a click inside the content may be what closes it.
    public func discard(fading duration: TimeInterval = 0) {
        ignoresMouseEvents = true
        if duration == 0 { orderOut(nil) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().alphaValue = 0
        } completionHandler: { [self] in
            MainActor.assumeIsolated {
                orderOut(nil)
                contentView = nil
            }
        }
    }
}
