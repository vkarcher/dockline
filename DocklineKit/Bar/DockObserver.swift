import AppKit
import ApplicationServices

/// Tells where the Dock is, from events only: its tiles coming and going, spaces, screens and its own preferences.
final class DockObserver: NSObject {
    /// Nil while the Dock hides itself; its last place while a full-screen app pushes it away or it cannot be read.
    private(set) var geometry: DockGeometry?
    /// How far it has slid off the screen from there.
    private(set) var descent: CGFloat = 0
    private let changed: () -> Void
    private var tokens: [(NotificationCenter, any NSObjectProtocol)] = []
    private var running: NSKeyValueObservation?
    private var settling: Task<Void, Never>?
    private var resizing: Any?
    /// Followed by the desktop's own place meanwhile: reading here would only hold the main thread.
    var isSliding = false
    /// Until when to read it slowly, then at each frame.
    private var watch = ContinuousClock.now, closeWatch = ContinuousClock.now
    private var tiles: (observer: AXObserver, pid: pid_t)?

    init(changed: @escaping () -> Void) { self.changed = changed }

    func start() {
        guard tokens.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification)
        observe(workspace, NSWorkspace.didWakeNotification)
        // Unlike the launch notifications, this covers the Dock's own restart.
        running = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor in if self?.running != nil { self?.refresh() } }
        }
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        // Posted by the Dock when System Settings or `defaults` and a restart change its size, side or hiding.
        // Delivered at once: by default macOS holds them back while the app is not active, which is always.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(preferencesChanged),
                                                            name: .init("com.apple.dock.prefchanged"), object: nil,
                                                            suspensionBehavior: .deliverImmediately)
        // It says nothing while its size changes (measured on 27.3): from its divider, or in System Settings.
        resizing = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseWentDown() }
        }
        refresh()
    }

    /// Where it is right now, read once without watching it; nil while it is hidden or away.
    static func currentPlace() -> DockGeometry? {
        DockObserver {}.current(atRest: true).0
    }

    private func mouseWentDown() {
        let isOnDock = geometry?.frame.insetBy(dx: -10, dy: -10).contains(NSEvent.mouseLocation) == true
        if isOnDock || NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.systempreferences" { refresh() }
    }

    func stop() {
        if let resizing { NSEvent.removeMonitor(resizing) }
        resizing = nil
        isSliding = false
        for (center, token) in tokens { center.removeObserver(token) }
        tokens = []
        running = nil
        DistributedNotificationCenter.default().removeObserver(self)
        settling?.cancel()
        settling = nil
        detachTiles()
        geometry = nil
        descent = 0
    }

    /// Reads now, then follows the Dock's own animation frame by frame. It may start late, as an app that quits keeps its tile
    /// a moment, so the reads go on slowly for a while after the last move.
    func refresh() {
        read()
        let clock = ContinuousClock()
        watch = max(watch, clock.now + .seconds(1.5))
        closeWatch = max(closeWatch, clock.now + .milliseconds(400))
        guard settling == nil else { return }
        settling = Task { [weak self] in
            // Resized by hand, the Dock may rest for as long as the button is held.
            while let watch = self?.watch, clock.now < watch || NSEvent.pressedMouseButtons & 1 != 0 {
                let isClose = self.map { clock.now < $0.closeWatch } ?? false
                do { try await Task.sleep(for: .milliseconds(isClose ? 8 : 60)) } catch { return }
                guard let self else { return }
                if read() {
                    self.watch = max(self.watch, clock.now + .milliseconds(500))
                    closeWatch = max(closeWatch, clock.now + .milliseconds(120))
                }
            }
            guard let self else { return }
            settling = nil
            read(atRest: true)
        }
    }

    @objc private nonisolated func preferencesChanged() { MainActor.assumeIsolated { refresh() } }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        tokens.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }))
    }

    /// At rest, a Dock on the screen stands where it is: nothing is left of a slide.
    @discardableResult
    private func read(atRest: Bool = false) -> Bool {
        guard !isSliding else { return false }
        let (new, slide) = current(atRest: atRest)
        guard new != geometry || slide != descent else { return false }
        (geometry, descent) = (new, slide)
        changed()
        return true
    }

    private func current(atRest: Bool) -> (DockGeometry?, descent: CGFloat) {
        let unchanged = (geometry, descent)
        guard AXIsProcessTrusted() else { return (nil, 0) }
        // Any process that ends can leave the Dock out of this list for some 50 ms (measured on 27.3): taking it for gone
        // would close every widget and open them again.
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier else { return unchanged }
        let dock = AXUIElementCreateApplication(pid)
        // A busy Dock must not hold the main thread for AX's default 6 s.
        AXUIElementSetMessagingTimeout(dock, 0.2)
        if !tokens.isEmpty { attachTiles(of: dock, pid: pid) }
        // The application's own answer to autohide: such a Dock comes and goes with the pointer, the widgets would flicker.
        guard UserDefaults(suiteName: "com.apple.dock")?.bool(forKey: "autohide") != true else { return (nil, 0) }
        // A Dock too busy to answer, or starting again, has not moved: the widgets stay where they are.
        guard let list = (AXAttributes.attribute(kAXChildrenAttribute, of: dock) as? [AXUIElement])?.first else { return unchanged }
        AXUIElementSetMessagingTimeout(list, 0.2)
        guard let frame = AXAttributes.value(AXAttributes.attribute("AXFrame", of: list), as: .cgRect, initial: CGRect.zero)
        else { return unchanged }
        let flipped = frame.flippedFromAccessibility
        let isVertical = AXAttributes.attribute(kAXOrientationAttribute, of: list) as? String == kAXVerticalOrientationValue
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: flipped.midX, y: flipped.midY)) }?.frame
        let edge: DockGeometry.Edge = !isVertical ? .bottom : screen.map { flipped.midX < $0.midX ? .left : .right } ?? geometry?.edge ?? .left
        // Measured on 27.3: the list announces itself 5 pt off the plate one sees, while its tiles stand exactly on it.
        var error = AXError.success
        let tile = (AXAttributes.attribute(kAXChildrenAttribute, of: list, error: &error) as? [AXUIElement])?.first
        if let tile { AXUIElementSetMessagingTimeout(tile, 0.2) }
        let tileFrame = tile.flatMap { AXAttributes.value(AXAttributes.attribute("AXFrame", of: $0, error: &error), as: .cgRect, initial: CGRect.zero) }
        if tileFrame == nil, error == .cannotComplete { return unchanged }
        let plate = (tileFrame?.flippedFromAccessibility).map { DockGeometry.plate(flipped, onLineOf: $0, edge: edge) } ?? flipped
        // Away for a full-screen app, whose space the widgets are not in: they wait under the screen, to come back with it.
        if let known = geometry, known.edge == edge, let slide = known.descent(to: plate) {
            let isSliding = !atRest && known.frame.size == plate.size && screen == known.screen
            if isSliding || screen.map({ DockGeometry(frame: plate, screen: $0, edge: edge).isInPlace }) != true { return (known, slide) }
        }
        guard let screen else { return unchanged }
        let new = DockGeometry(frame: plate, screen: screen, edge: edge)
        return new.isInPlace ? (new, 0) : unchanged
    }

    // MARK: - Tiles

    /// The Dock announces each tile it adds or removes; a restarted Dock is a new process to follow.
    private func attachTiles(of dock: AXUIElement, pid: pid_t) {
        guard tiles?.pid != pid else { return }
        detachTiles()
        var observer: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, context in
            guard let context else { return }
            let dock = Unmanaged<DockObserver>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { dock.refresh() }
        }, &observer) == .success, let observer else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        for name in [kAXCreatedNotification, kAXUIElementDestroyedNotification] {
            AXObserverAddNotification(observer, dock, name as CFString, context)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        tiles = (observer, pid)
    }

    private func detachTiles() {
        if let tiles { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(tiles.observer), .commonModes) }
        tiles = nil
    }
}
