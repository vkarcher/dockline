import AppKit

/// Follows the desktop as macOS slides it away for a full-screen app and back. The Dock goes down in step with it, and its own
/// place, read through Accessibility, comes late and in whole points: the desktop travels some 36 times as far.
final class DesktopSlide: NSObject {
    /// False over a full-screen app.
    private(set) var isInSight = false
    /// 0 in place, 1 away; nil unless macOS is sliding the desktop, or just has.
    private(set) var progress: CGFloat?
    var isFollowing: Bool { link != nil }
    private let changed: () -> Void
    private var screen = CGRect.null
    /// Clear windows in the bottom corners of the desktops only: macOS tells when one enters or leaves the screen, which is when
    /// a slide starts, by the trackpad too. Gestures are never tapped: one left open blocks every swipe until a restart.
    private var corners: [OverlayPanel] = []
    private var occlusion: (any NSObjectProtocol)?
    private var link: CADisplayLink?
    private var last: (progress: CGFloat, time: CFTimeInterval)?
    /// The last three, in progress per second: a late reading doubles one of them, never the middle one.
    private var speeds: [CGFloat] = []
    /// The ways the desktop can go with the Dock following. Pulled where no full-screen app stands, it gives a little without it.
    private var ways: (left: Bool, right: Bool) = (true, true)
    private var lastMove: CFTimeInterval = 0
    /// What the late start left to catch up.
    private var lateness: CGFloat = 0
    /// Between two spaces (measured on 27.3).
    private static let spaceGap: CGFloat = 64
    /// What is drawn now is seen when macOS has moved on. In frames, leaving the desktop and coming back: the drawing takes
    /// longer to show on the way out (filmed on 27.3, at 120 Hz).
    private static let lead: (out: CGFloat, back: CGFloat) = (2.1, 0.5)

    init(changed: @escaping () -> Void) { self.changed = changed }

    func watch(_ screen: CGRect?) {
        guard let screen else {
            corners.forEach { $0.close() }
            corners = []
            if let occlusion { NotificationCenter.default.removeObserver(occlusion) }
            occlusion = nil
            isInSight = false
            stopFollowing()
            return
        }
        self.screen = screen
        let isNew = corners.isEmpty, size = CGSize(width: 4, height: 2)
        if isNew {
            corners = (0..<2).map { _ in
                OverlayPanel(level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1),
                             behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone])
            }
        }
        for (corner, x) in zip(corners, [screen.minX, screen.maxX - size.width]) {
            let frame = CGRect(origin: CGPoint(x: x, y: screen.minY), size: size)
            if corner.frame != frame { corner.setFrame(frame, display: true) }
        }
        guard isNew else { return }
        // Just ordered in, they report themselves occluded until the next turn: the notification follows.
        occlusion = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil,
                                                           queue: .main) { [weak self] notification in
            let window = (notification.object as? NSWindow).map(ObjectIdentifier.init)
            MainActor.assumeIsolated { if self?.corners.contains(where: { ObjectIdentifier($0) == window }) == true { self?.cornersDidChange() } }
        }
        for corner in corners {
            corner.ignoresMouseEvents = true
            corner.orderFrontRegardless()
        }
    }

    private func cornersDidChange() {
        let wasInSight = isInSight
        isInSight = corners.contains { $0.occlusionState.contains(.visible) }
        lastMove = CACurrentMediaTime()
        if link == nil {
            (last, speeds, lateness, ways) = (nil, [], 0, (true, true))
            let display = NSScreen.screens.first { $0.frame == screen }
            // The desktop goes left to show what stands on its right.
            if wasInSight, let id = display?.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID,
               let neighbours = WindowServer.fullScreenNeighbours(on: id) { ways = (neighbours.right, neighbours.left) }
            link = display?.displayLink(target: self, selector: #selector(follow))
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link?.add(to: .main, forMode: .common)
            // Coming back, the widgets wait under the screen until told; going, they are still in place.
            if let now = read(), now > 0, now < 1 { lateness = (wasInSight ? 0 : 1) - now }
        }
        changed()
    }

    private func stopFollowing() {
        link?.invalidate()
        (link, progress, last) = (nil, nil, nil)
    }

    private func read() -> CGFloat? {
        guard let corner = corners.first,
              let window = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(corner.windowNumber)) as? [[CFString: Any]])?.first,
              let bounds = window[kCGWindowBounds].flatMap({ CGRect(dictionaryRepresentation: $0 as! CFDictionary) }) else { return nil }
        guard window[kCGWindowIsOnscreen] as? Bool == true else { return 1 }
        let offset = bounds.minX - screen.minX
        return (offset < 0 ? ways.left : ways.right) ? min(1, abs(offset) / (screen.width + Self.spaceGap)) : 0
    }

    @objc private func follow(_ link: CADisplayLink) {
        guard let now = read() else {
            // The corner went with its screen: the link would ask for it at every frame, for ever.
            if link.timestamp - (last?.time ?? lastMove) > 1 {
                stopFollowing()
                changed()
            }
            return
        }
        let before = last
        last = (now, link.timestamp)
        if now != before?.progress { lastMove = link.timestamp }
        let isAtAnEnd = now == 0 || now == 1
        if isAtAnEnd, link.timestamp - lastMove > 0.3 {
            stopFollowing()
            changed()
            return
        }
        // Zoomed to full screen instead of slid, the desktop never travels: the Dock's own place tells then.
        guard progress != nil || !isAtAnEnd else { return }
        if let before { speeds = speeds.suffix(2) + [(now - before.progress) / max(link.timestamp - before.time, 0.001)] }
        let speed = speeds.isEmpty ? 0 : speeds.sorted()[speeds.count / 2]
        lateness = abs(lateness) < 0.01 ? 0 : lateness * 0.6
        let ahead = speed * link.duration * (speed > 0 ? Self.lead.out : Self.lead.back)
        let next = isAtAnEnd ? now : min(1, max(0, now + ahead + lateness))
        guard next != progress else { return }
        progress = next
        changed()
    }
}
