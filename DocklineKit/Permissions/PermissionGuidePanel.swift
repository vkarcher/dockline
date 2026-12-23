import AppKit
import SwiftUI

/// Where the card goes around the window of System Settings, and the way its arrow points.
nonisolated struct GuidePlacement: Equatable {
    let origin: CGPoint
    let arrow: String
}

nonisolated extension GuidePlacement {
    private static let gap: CGFloat = 10
    /// The lists are at the right of this sidebar.
    private static let sidebar: CGFloat = 215

    /// Below the list, else beside the window, else over its foot.
    init(card: CGSize, settings: CGRect, screen: CGRect) {
        let lowest = screen.minY + Self.gap, highest = max(lowest, screen.maxY - card.height - Self.gap)
        let leftmost = screen.minX + Self.gap, rightmost = max(leftmost, screen.maxX - card.width - Self.gap)
        let centered = min(max(settings.minX + (settings.width + Self.sidebar - card.width) / 2, leftmost), rightmost)
        let beside = min(max(settings.midY - card.height / 2, lowest), highest)
        if settings.minY - Self.gap - card.height >= screen.minY {
            (origin, arrow) = (CGPoint(x: centered, y: settings.minY - Self.gap - card.height), "arrow.up")
        } else if settings.maxX + Self.gap + card.width <= screen.maxX {
            (origin, arrow) = (CGPoint(x: settings.maxX + Self.gap, y: beside), "arrow.left")
        } else if settings.minX - Self.gap - card.width >= screen.minX {
            (origin, arrow) = (CGPoint(x: settings.minX - Self.gap - card.width, y: beside), "arrow.right")
        } else {
            (origin, arrow) = (CGPoint(x: centered, y: min(max(settings.minY + Self.gap, lowest), highest)), "arrow.up")
        }
    }
}

/// Never becomes key: System Settings keeps the keyboard.
final class PermissionGuidePanel: NSPanel {
    let card: PermissionCard
    /// The window to stay beside, read again at each frame.
    private(set) var settings: SystemSettingsWindow?
    private var size = CGSize.zero
    private var link: CADisplayLink?
    /// How far the card still is from its place: it glides there, and keeps up with the window meanwhile.
    private var drift = CGVector.zero
    private var hasArrived = false

    init(card: PermissionCard) {
        self.card = card
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        alphaValue = 0
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = FirstMouseHostingView(rootView: PermissionCardView(card: card))
        link = NSScreen.main?.displayLink(target: self, selector: #selector(step))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }

    /// The link holds the panel until then.
    override func close() {
        link?.invalidate()
        super.close()
    }

    override var canBecomeKey: Bool { false }

    func follow(_ window: SystemSettingsWindow?) {
        settings = window
        // Laying the card out again at each frame would cost more than moving it.
        size = contentView?.fittingSize ?? .zero
    }

    @objc private func step(_ link: CADisplayLink) {
        settings = settings?.updated
        guard let settings, settings.isInFront else {
            if isVisible { orderOut(nil) }
            return
        }
        let screen = NSScreen.screens.max { area($0.frame, settings.frame) < area($1.frame, settings.frame) }
        guard size != .zero, let screen else { return }
        let placement = GuidePlacement(card: size, settings: settings.frame, screen: screen.visibleFrame)
        let decay = exp(-(link.targetTimestamp - link.timestamp) / 0.09)
        drift = CGVector(dx: drift.dx * decay, dy: drift.dy * decay)
        if !hasArrived {
            hasArrived = true
            // From the button that was clicked, so the eye follows the card to the list.
            let pointer = NSEvent.mouseLocation
            glide(from: CGPoint(x: pointer.x - size.width / 2, y: pointer.y - size.height / 2), to: placement.origin)
            NSAnimationContext.runAnimationGroup { $0.duration = 0.25; animator().alphaValue = 1 }
        } else if card.arrow != placement.arrow {
            glide(from: frame.origin, to: placement.origin)
        }
        if card.arrow != placement.arrow { card.arrow = placement.arrow }
        let target = CGRect(origin: CGPoint(x: placement.origin.x + drift.dx, y: placement.origin.y + drift.dy), size: size)
        if frame.size != size { setFrame(target, display: true) } else if frame.origin != target.origin { setFrameOrigin(target.origin) }
        if !isVisible { orderFrontRegardless() }
    }

    private func glide(from origin: CGPoint, to place: CGPoint) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return drift = .zero }
        drift = CGVector(dx: origin.x - place.x, dy: origin.y - place.y)
    }

    private func area(_ first: CGRect, _ second: CGRect) -> CGFloat {
        let common = first.intersection(second)
        return common.isNull ? 0 : common.width * common.height
    }
}
