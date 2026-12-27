import AppKit
import Observation
import SwiftUI

/// Key while open, so Escape reaches it, without taking the app forward.
final class DockDrawerPanel: OverlayPanel {
    var onCancel: () -> Void = {}
    var onResign: () -> Void = {}
    /// True when the drawer had a use for the key.
    var onKey: (DrawerKey) -> Bool = { _ in false }

    init() {
        super.init(level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow))),
                   behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone])
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }

    /// Only what no text field wanted comes here.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { return onCancel() }
        let key: DrawerKey? = switch event.specialKey {
        case .leftArrow: .page(-1)
        case .rightArrow: .page(1)
        default: event.charactersIgnoringModifiers == "s" ? .search : nil
        }
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]), let key, onKey(key) else { return super.keyDown(with: event) }
    }

    /// Another app or window came forward.
    override func resignKey() {
        super.resignKey()
        onResign()
    }
}

enum DrawerKey: Equatable { case page(Int), search }

/// What the drawer's view follows to grow and shrink.
@Observable
final class DockDrawerPresentation {
    var isOpen = false
    var level: DrawerLevel
    /// What is typed in the search field over the drawer; nil while there is none.
    var query: String?
    /// The pages on screen take the keys while they are there.
    @ObservationIgnored var onKey: ((DrawerKey) -> Bool)?
    /// The plate and the search over it, without the window's empty room.
    @ObservationIgnored var height: CGFloat = 0 { didSet { if height < oldValue { onShrink?() } } }
    @ObservationIgnored var onShrink: (() -> Void)?

    init(level: DrawerLevel) { self.level = level }
}

/// One drawer at a time, above its widget; its window exists only while it shows.
final class DockDrawerController {
    /// How far down the drawer starts, over its widget.
    static let sink: CGFloat = 35

    private unowned let widgets: DockWidgets
    private(set) var widget: DockWidget?
    private var panel: DockDrawerPanel?
    private var presentation = DockDrawerPresentation(level: .glance)
    private var monitors: [Any] = []
    private var anchor: Anchor?
    private var departure: Task<Void, Never>?
    private var hasEntered = false
    private var release: Task<Void, Never>?

    struct Anchor {
        let widget, bar, screen: CGRect
    }

    init(widgets: DockWidgets) { self.widgets = widgets }

    func advance(_ widget: DockWidget, above anchor: Anchor) {
        let isSame = widget == self.widget
        let level = DrawerLevel.afterClick(on: isSame ? presentation.level : nil, first: widgets.options.firstLevel(of: widget),
                                           levels: widget.levels)
        guard let level else { return close() }
        guard !isSame else {
            presentation.query = nil
            return presentation.level = level
        }
        close()
        open(widget, at: level, above: anchor)
    }

    /// The Dock moved, or went away with its widgets: a drawer left behind would float over nothing.
    func widgetDidMove(to anchor: Anchor?) {
        guard let anchor else { return close(animated: false) }
        self.anchor = anchor
        panel?.setFrame(Self.frame(above: anchor), display: true)
    }

    private static func frame(above anchor: Anchor) -> CGRect {
        let margin = DockWidgetMetrics.drawerMargin
        return CGRect(x: DockWidgetMetrics.drawerX(over: anchor.widget, bar: anchor.bar, screen: anchor.screen) - margin,
                      y: anchor.widget.maxY + DockWidgetMetrics.drawerGap - margin - sink,
                      width: DockWidgetMetrics.fullWidth + 2 * margin, height: DockWidgetMetrics.drawerWindowHeight)
    }

    private func open(_ widget: DockWidget, at level: DrawerLevel, above anchor: Anchor) {
        self.widget = widget
        self.anchor = anchor
        hasEntered = false
        if widget == .calendar { widgets.options.calendarPage = .brief }
        let presentation = DockDrawerPresentation(level: level)
        self.presentation = presentation
        let panel = DockDrawerPanel()
        let host = FirstMouseHostingView(rootView: DockDrawerView(widgets: widgets, widget: widget, presentation: presentation))
        host.sizingOptions = []
        let unfolding = UnfoldingView(holding: host)
        panel.contentView = unfolding
        panel.setFrame(Self.frame(above: anchor), display: true)
        // A drawer on its way out also loses the key focus, to the one that follows it: only the current one may close.
        panel.onResign = { [weak self, weak panel] in
            if let self, self.panel === panel { self.pointerWentElsewhere() }
        }
        // Escape leaves the search first.
        panel.onCancel = { [weak self, weak presentation, weak panel] in
            if presentation?.query != nil { presentation?.query = nil } else if let self, self.panel === panel { self.close() }
        }
        // The glance has no pages: those it came from may still be listening.
        panel.onKey = { [weak presentation] in presentation?.level == .full ? presentation?.onKey?($0) ?? false : false }
        // The plate left the pointer, which did not move: only leaving again closes the drawer.
        presentation.onShrink = { [weak self] in
            if let self, departure == nil, !holdsPointer { hasEntered = false }
        }
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        watchClicks()
        watchPointer()
        // On the next turn, so the closed state is laid out first and the opening has something to animate from.
        Task {
            presentation.isOpen = true
            unfolding.unfold(true)
        }
    }

    func close(animated: Bool = true) {
        guard widget != nil else { return }
        widget = nil
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        departure?.cancel()
        departure = nil
        // Leaves on its own, so the next drawer can rise at the same time.
        let leaving = panel
        panel = nil
        let closed = presentation
        closed.isOpen = false
        (leaving?.contentView as? UnfoldingView)?.unfold(false)
        Task {
            if animated { try? await Task.sleep(for: DockDrawerView.closing) }
            leaving?.orderOut(nil)
            // Ends the drawer's tasks with it.
            leaving?.contentView = nil
            // It holds the view that holds the presentation.
            closed.onKey = nil
        }
    }

    private var takesFiles: Bool { widget.flatMap { widgets.hosted[$0] }?.takesFiles == true }

    private func pointerWentElsewhere() {
        guard takesFiles, OutsidePress.isUnderWay else { return close() }
        guard release == nil, let panel else { return }
        release = Task { [weak self] in
            let hasFile = await OutsidePress.bringsFile { panel.frame }
            guard let self else { return }
            release = nil
            guard self.panel === panel else { return }
            if hasFile { panel.makeKey() } else { close() }
        }
    }

    private func watchClicks() {
        // Clicks in other apps, then in this app's own windows: the bar toggles its drawer itself.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerWentElsewhere() }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            MainActor.assumeIsolated {
                if !(event.window is DockDrawerPanel), !(event.window is DockBarPanel) { self?.close() }
            }
            return event
        }) { monitors.append(monitor) }
    }

    // MARK: - Leaving

    /// Leaving the drawer and its widget closes it.
    private func watchPointer() {
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerDidMove() }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.pointerDidMove() }
            return event
        }) { monitors.append(monitor) }
        // A click opened it: the pointer is already there, and may leave without a move seen inside.
        pointerDidMove()
    }

    private var holdsPointer: Bool {
        guard let panel, let anchor else { return false }
        let margin = DockWidgetMetrics.drawerMargin
        let plate = CGRect(x: panel.frame.minX + margin, y: anchor.widget.maxY, width: DockWidgetMetrics.fullWidth,
                           height: presentation.height + DockWidgetMetrics.drawerGap)
        return [plate, anchor.widget].contains { $0.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) }
    }

    private func pointerDidMove() {
        if holdsPointer {
            hasEntered = true
            departure?.cancel()
            departure = nil
        } else if hasEntered, departure == nil, !takesFiles {
            departure = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(0.5)) } catch { return }
                guard let self else { return }
                departure = nil
                // Typing in it, or dragging from it, is still using it.
                if !holdsPointer, NSEvent.pressedMouseButtons == 0, !(panel?.firstResponder is NSText) { close() }
            }
        }
    }
}
