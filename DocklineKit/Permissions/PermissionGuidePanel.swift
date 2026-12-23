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

/// Never becomes key: System Settings keeps the keyboard, and its list stays ready for the drop.
final class PermissionGuidePanel: NSPanel {
    let card: PermissionCard
    private var arrival = Date.distantPast

    init(card: PermissionCard) {
        self.card = card
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = FirstMouseHostingView(rootView: PermissionCardView(card: card))
    }

    override var canBecomeKey: Bool { false }

    func follow(_ settings: SystemSettingsWindow) {
        guard settings.isInFront else { return orderOut(nil) }
        let size = contentView?.fittingSize ?? .zero
        let screen = NSScreen.screens.max { area($0.frame, settings.frame) < area($1.frame, settings.frame) }
        guard size != .zero, let screen else { return }
        let placement = GuidePlacement(card: size, settings: settings.frame, screen: screen.visibleFrame)
        if card.arrow != placement.arrow { card.arrow = placement.arrow }
        let target = CGRect(origin: placement.origin, size: size)
        if arrival == .distantPast {
            fly(to: target)
        } else if Date.now >= arrival {
            if frame != target { setFrame(target, display: true) }
            if !isVisible { orderFrontRegardless() }
        }
    }

    /// The first time, the card leaves from the button that was clicked, so the eye follows it to the list.
    private func fly(to target: CGRect) {
        let reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let pointer = NSEvent.mouseLocation, duration = 0.5
        arrival = .now + duration
        setFrame(reducesMotion ? target : target.offsetBy(dx: pointer.x - target.midX, dy: pointer.y - target.midY), display: true)
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            animator().setFrame(target, display: true)
            animator().alphaValue = 1
        }
    }

    private func area(_ first: CGRect, _ second: CGRect) -> CGFloat {
        let common = first.intersection(second)
        return common.isNull ? 0 : common.width * common.height
    }
}
