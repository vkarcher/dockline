import AppKit
import Observation

/// Widgets on the Dock's line, in the free space at its sides, each opening a drawer above it.
@Observable
public final class DockWidgets {
    var placements: [DockWidgetPlacement] {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(placements), forKey: Self.placementsKey)
            if placements != oldValue { layOut() }
        }
    }
    public let options = DockWidgetOptions()
    let monitor: Monitor
    let alerts = StatsAlerts()
    public let batteries = DeviceBatteries()
    /// Off, the batteries are neither read nor watched, and their widget is away.
    public var hasBatteries = false {
        didSet {
            guard hasBatteries != oldValue else { return }
            if hasBatteries {
                // The alerts need it even while the widgets are off.
                alerts.start()
                batteries.onChange = { [weak self] in self?.batteriesDidChange($0) }
                options.batteriesDidChange = { [weak self] in if let self { batteries.follow(options.batteries.devices) } }
                batteries.follow(options.batteries.devices)
                batteries.start()
            } else {
                batteries.stop()
                batteries.onChange = nil
                options.batteriesDidChange = nil
            }
            layOut()
        }
    }
    private(set) var hosted: [DockWidget: HostedWidget] = [:]
    public let music = MusicPlayer()
    public let agenda = CalendarAgenda()
    public let weather = WeatherService()
    public let usages = AppUsages()
    /// Every widget away at once; which ones the owner chose is kept.
    public var isHidden = UserDefaults.standard.bool(forKey: hiddenKey) {
        didSet {
            UserDefaults.standard.set(isHidden, forKey: Self.hiddenKey)
            if isHidden != oldValue { layOut() }
        }
    }
    /// The widgets whose data the app also draws elsewhere, and those of them in sight there.
    @ObservationIgnored private var elsewhere: (placed: Set<DockWidget>, shown: Set<DockWidget>) = ([], [])
    /// Where a drawer or a widget's menu leads outside the bar.
    @ObservationIgnored public var openCleaner: (() -> Void)?
    /// Shows `ActivityView`; nil leaves Apple's Activity Monitor to the button.
    @ObservationIgnored public var openActivity: (() -> Void)?
    @ObservationIgnored public var openSettings: () -> Void = {}

    /// The widgets in place on each side, in order; empty while the Dock is away.
    private(set) var laidOut: [DockSide: [DockWidgetPlacement]] = [:]
    private(set) var barSize = DockBarSize()
    /// The placed widgets that found no room beside the Dock.
    private(set) var leftOut: Set<DockWidget> = []

    /// Said on the stage for a moment.
    var roomNotice: RoomNotice? { didSet { roomNotices += 1 } }
    /// Tells the same notice said again from the first one.
    private(set) var roomNotices = 0

    @ObservationIgnored let history: StatsHistory
    @ObservationIgnored private var batteryAlerts = BatteryAlertTracker()
    private var isStarted = false
    /// The history grows only while the metrics are beside the Dock.
    var isRecording: Bool { isStarted && isShown(.stats) }
    @ObservationIgnored private lazy var dock = DockObserver { [weak self] in self?.layOut() }
    @ObservationIgnored private lazy var bars = DockBarController(widgets: self)
    @ObservationIgnored private var sleepObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var trust: Task<Void, Never>?
    @ObservationIgnored private var idleMusic: Task<Void, Never>?
    private static let placementsKey = "dockWidgets.placements", hiddenKey = "dockWidgets.isHidden"

    public init(monitor: Monitor, historyFolder: URL) {
        self.monitor = monitor
        history = StatsHistory(folder: historyFolder)
        placements = DockWidgetPlacement.completed(UserDefaults.standard.data(forKey: Self.placementsKey)
            .flatMap { try? JSONDecoder().decode([DockWidgetPlacement].self, from: $0) } ?? [])
    }

    public func start() {
        isStarted = true
        dock.start()
        alerts.start()
        monitor.onSample = { [weak self] in self?.record($0) }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil,
                                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.history.flush() }
        }
        agenda.reminders.onPermission = { [alerts] in Task { await alerts.refreshPermission() } }
        // Emits the current state first, then each change; nothing runs in between.
        idleMusic = Task { [weak self, music, options] in
            for await _ in Observations({ options.idleMusic == .keep ? .keep : music.track == nil ? options.idleMusic : .keep }) { self?.layOut() }
        }
        // The Dock can only be found once Accessibility is granted; the widgets then appear without a restart.
        if !Accessibility.shared.isTrusted {
            trust = Task { [weak self] in
                await Accessibility.shared.untilTrusted()
                if !Task.isCancelled { self?.dock.refresh() }
            }
        }
        layOut()
    }

    public func stop() {
        isStarted = false
        trust?.cancel()
        trust = nil
        idleMusic?.cancel()
        idleMusic = nil
        dock.stop()
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
        layOut()
        monitor.onSample = nil
        history.flush()
    }

    /// The minutes not written yet would be lost with the process.
    public func willQuit() { if isStarted { history.flush() } }

    // MARK: - Hosted widgets

    /// Brings a widget the app draws itself; nil takes it away.
    public func host(_ widget: DockWidget, _ content: HostedWidget?) {
        guard content != nil || hosted[widget] != nil else { return }
        hosted[widget] = content
        layOut()
    }

    /// Nothing happens when it is open already, or when the widget is not beside the Dock.
    public func openDrawer(of widget: DockWidget) { bars.openDrawer(widget) }

    // MARK: - Layout

    func hugsTrailing(_ side: DockSide) -> Bool { dock.geometry.map { DockWidgetMetrics.hugsTrailing(side, in: $0) } ?? (side == .left) }

    /// Waits for the Dock's place, which tells the room there is.
    private func placeNewcomers(_ geometry: DockGeometry) {
        let new = DockWidget.hosted.filter { widget in hosted[widget] != nil && !placements.contains { $0.widget == widget } }
        guard !new.isEmpty else { return }
        placements = new.reduce(placements) { DockLayout.joined($0, by: $1, isAvailable: isAvailable) { arrangement($0, geometry) } }
    }

    private func arrangement(_ placements: [DockWidgetPlacement], _ geometry: DockGeometry) -> [DockSide: [DockWidgetPlacement]] {
        DockLayout.fitted(wanted(placements), height: geometry.strip(.left).height, lengths: geometry.lengths).laidOut
    }

    private func layOut() {
        if isStarted, let geometry = dock.geometry { placeNewcomers(geometry) }
        var laidOut: [DockSide: [DockWidgetPlacement]] = [:], leftOut: Set<DockWidget> = []
        if isStarted, !isHidden, let geometry = dock.geometry {
            let size: DockBarSize
            (size, laidOut, leftOut) = DockLayout.fitted(shown(placements), height: geometry.strip(.left).height, lengths: geometry.lengths)
            if size != barSize { barSize = size }
        }
        if leftOut != self.leftOut { self.leftOut = leftOut }
        if laidOut != self.laidOut { self.laidOut = laidOut }
        bars.update(laidOut, geometry: isStarted ? dock.geometry : nil, descent: dock.descent)
        visibilityDidChange()
    }

    func settled(_ order: [DockWidgetPlacement], changing widget: DockWidget) -> (order: [DockWidgetPlacement], notice: RoomNotice?) {
        guard isStarted, let geometry = dock.geometry else { return (order, nil) }
        // The music counts even while it steps back: it needs its room at the next track.
        return DockLayout.settled(order, changing: widget, from: placements) { arrangement($0, geometry) }
    }

    func place(_ order: [DockWidgetPlacement], changing widget: DockWidget) {
        let settled = settled(order, changing: widget)
        roomNotice = settled.notice
        if settled.order != placements { placements = settled.order }
    }

    /// The Dock's plate on the screen; nil while it hides or a full-screen app pushes it away.
    public static var dockFrame: CGRect? { DockObserver.currentPlace()?.frame }

    /// Room on the Dock's line for something `aspect` times as wide as the Dock is high, past the widgets; nil without any, or without the Dock.
    public func freeSpot(aspect: CGFloat) -> CGRect? {
        guard let geometry = DockObserver.currentPlace() else { return nil }
        for side in [DockSide.right, .left] {
            let strip = geometry.strip(side), width = (strip.height * aspect).rounded(), placed = laidOut[side] ?? []
            let taken = placed.isEmpty ? 0 : barSize.width(placed) + DockWidgetMetrics.spacing
            let x = DockWidgetMetrics.hugsTrailing(side, in: geometry) ? strip.maxX - taken - width : strip.minX + taken
            if x >= strip.minX, x + width <= strip.maxX { return CGRect(x: x, y: strip.minY, width: width, height: strip.height) }
        }
        return nil
    }

    /// The desktop comes or goes, and the Dock with it.
    func desktopDidMove(isSliding: Bool) {
        guard isSliding != dock.isSliding || !isSliding else { return }
        dock.isSliding = isSliding
        dock.refresh()
    }

    private func wanted(_ placements: [DockWidgetPlacement]) -> [DockWidgetPlacement] { placements.filter { $0.isShown && isAvailable($0.widget) } }

    /// The music widget may step back while nothing plays.
    private func shown(_ placements: [DockWidgetPlacement]) -> [DockWidgetPlacement] {
        wanted(placements).compactMap { placement in
            guard placement.widget == .music, music.track == nil else { return placement }
            switch options.idleMusic {
            case .keep: return placement
            case .hide: return nil
            case .compact:
                var placement = placement
                placement.form = .compact
                return placement
            }
        }
    }

    /// False while the app that carries the kit does not provide it.
    public func isAvailable(_ widget: DockWidget) -> Bool {
        switch widget {
        case .batteries: hasBatteries
        case _ where DockWidget.hosted.contains(widget): hosted[widget] != nil
        default: true
        }
    }

    public func isShown(_ widget: DockWidget) -> Bool { placements.contains { $0.widget == widget && $0.isShown } }
    public func setShown(_ widget: DockWidget, _ isShown: Bool) { update(widget) { $0.isShown = isShown } }

    func update(_ widget: DockWidget, _ change: (inout DockWidgetPlacement) -> Void) {
        guard let index = placements.firstIndex(where: { $0.widget == widget }) else { return }
        change(&placements[index])
    }

    /// Runs only the sources of placed widgets, and their refreshes only while somebody can see them.
    func visibilityDidChange() {
        // Hidden ones go on with their alerts, their history and their reminders.
        let beside = isStarted ? Set(placements.filter(\.isShown).map(\.widget)) : []
        let inSight = Set(bars.isInSight ? laidOut.values.joined().map(\.widget) : [])
        let placed = beside.union(elsewhere.placed), shown = inSight.union(elsewhere.shown)
        placed.contains(.music) ? music.start() : music.stop()
        placed.contains(.calendar) ? agenda.start() : agenda.stop()
        batteries.setShown(inSight.contains(.batteries), in: .dock)
        placed.contains(.weather) ? weather.setShown(shown.contains(.weather)) : weather.stop()
        monitor.widgetUse = !beside.contains(.stats) ? .none : inSight.contains(.stats) ? .shown : .hidden
    }

    /// Told by the app when a surface of its own shows the music, the calendar or the weather.
    public func setElsewhere(placed: Set<DockWidget>, shown: Set<DockWidget>) {
        guard elsewhere != (placed, shown) else { return }
        elsewhere = (placed, shown)
        visibilityDidChange()
    }

    private func batteriesDidChange(_ devices: [DeviceBattery]) {
        if let completed = options.batteries.completed(with: devices) { options.batteries = completed }
        for device in options.batteries.arranged(devices) {
            // Without permission nothing is marked as told, so the alert still comes once it is granted.
            if alerts.permission == .granted, let alert = batteryAlerts.evaluate(device, options.batteries) {
                BatteryAlertTracker.notify(alert, device)
            }
        }
    }

    private func record(_ sample: MonitorSample) {
        guard isShown(.stats) else { return }
        history.add(StatsRecord(sample))
        alerts.evaluate(sample)
    }
}
