import AppKit
import Observation

/// System figures: every 5 s while the feature is on, so the charts are not empty when the menu opens; every second while a view
/// shows them. Measured cost of the background rate: see docs/DESIGN.md.
@MainActor
@Observable
public final class Monitor {
    /// The battery is left out entirely on a Mac without one.
    public let metrics = Metric.allCases.filter { $0 != .battery || SystemSampler.battery() != nil }
    public private(set) var pinned: Set<Metric> = []
    /// The last samples, oldest first; kept while the feature is on, so the menu never opens on empty charts.
    public private(set) var samples: [MonitorSample] = []
    /// One sample every five seconds, for the Dock widgets: their figures change with their graphs, at a calm pace.
    private(set) var paced: [MonitorSample] = []

    /// Unless followed, the same figures without being told of the next ones: a view nobody sees must not be drawn again.
    public func samples(followed: Bool) -> [MonitorSample] { followed ? samples : _samples }
    func paced(followed: Bool) -> [MonitorSample] { followed ? paced : _paced }

    /// What the Dock widgets need of this one sampler, even while the « Moniteur » feature itself is off.
    enum WidgetUse {
        case none
        /// Nobody sees the widgets: a slow average feeds the history and the alerts.
        case hidden
        case shown
    }

    @ObservationIgnored var widgetUse = WidgetUse.none {
        didSet { if widgetUse != oldValue { update() } }
    }
    @ObservationIgnored var onSample: ((MonitorSample) -> Void)?

    @ObservationIgnored private var sampler = SystemSampler()
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var watchers = 0
    /// Those that show every figure: graphics, disk activity and each core.
    @ObservationIgnored private var detailedWatchers = 0
    @ObservationIgnored private var statusItems: [Metric: NSStatusItem] = [:]
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var statusSymbols: [String: NSImage] = [:]
    /// What each status item shows, so a tick with the same figure and symbol leaves it untouched.
    @ObservationIgnored private var statusShown: [Metric: (symbol: String, figure: String)] = [:]
    private static let statusFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    /// One minute at one sample a second; the charts size their width on it.
    public static let historyLength = 60

    public init() {
        pinned = Set(metrics.filter { UserDefaults.standard.bool(forKey: $0.pinnedKey) })
    }

    public var latest: MonitorSample? { samples.last }

    #if DEBUG
    /// Fills the history without sampling, for offscreen renders.
    func showSamples(_ samples: [MonitorSample]) {
        self.samples = samples
        paced = samples
        isSample = true
    }
    @ObservationIgnored private var isSample = false
    #endif

    public func start() {
        isStarted = true
        update()
    }

    public func stop() {
        isStarted = false
        update()
    }

    public func isPinned(_ metric: Metric) -> Bool { pinned.contains(metric) }

    public func setPinned(_ metric: Metric, _ on: Bool) {
        UserDefaults.standard.set(on, forKey: metric.pinnedKey)
        if on { pinned.insert(metric) } else { pinned.remove(metric) }
        update()
    }

    /// Samples every second for as long as the calling view's task lives. Detailed: with each core, the graphics processor and the disk activity.
    public func watch(detailed: Bool) async {
        #if DEBUG
        if isSample { return }
        #endif
        watchers += 1
        if detailed { detailedWatchers += 1 }
        update()
        // Suspends until the view's task is cancelled.
        try? await Task.sleep(for: .seconds(1_000_000_000))
        watchers -= 1
        if detailed { detailedWatchers -= 1 }
        update()
    }

    // MARK: - Sampling

    /// One timer serves the history, the views and the pinned items; none runs while the feature is off.
    private func update() {
        let shown = isStarted ? pinned : []
        for (metric, item) in statusItems where !shown.contains(metric) {
            NSStatusBar.system.removeStatusItem(item)
            statusItems[metric] = nil
            statusShown[metric] = nil
        }
        var added = false
        for metric in metrics where shown.contains(metric) && statusItems[metric] == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "monitor.\(metric.rawValue)"
            item.button?.imagePosition = .imageLeading
            statusItems[metric] = item
            added = true
        }
        if added { refresh() }

        // Pinned items exist only while the feature is on, so a stopped feature leaves no timer.
        let interval: TimeInterval? = switch (isStarted, widgetUse) {
        // The activity window measures by itself, whatever is turned on.
        case _ where detailedWatchers > 0: 1
        case (false, .none): nil
        case _ where watchers > 0: 1
        // Half the graphs' pace, so that one tick in two falls on it.
        case (_, .shown): Self.pace / 2
        case (true, _): shown.isEmpty ? Self.pace : 2
        case (false, .hidden): 30
        }
        // The next start must not join old points to new ones.
        if interval == nil {
            samples = []
            paced = []
        }
        // Read on the main thread, and slow: often enough only for those who look.
        sampler.diskCacheAge = watchers > 0 || widgetUse == .shown ? 60 : 600
        guard interval != timer?.timeInterval else { return }
        sampler.maxBaselineAge = max(5, (interval ?? 0) * 2)
        timer?.invalidate()
        timer = interval.map { interval in
            // The first tick comes early so that rates still measuring show a figure within a fraction of a second.
            let timer = Timer(fire: .now + 0.25, interval: interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            timer.tolerance = interval / 10
            RunLoop.main.add(timer, forMode: .common)
            return timer
        }
    }

    private func refresh() {
        let sample = sampler.sample(Set(metrics), forWidgets: widgetUse != .none || detailedWatchers > 0, withCores: detailedWatchers > 0)
        samples.append(sample)
        if samples.count > Self.historyLength { samples.removeFirst(samples.count - Self.historyLength) }
        pace(sample)
        onSample?(sample)
        for (metric, item) in statusItems {
            guard let button = item.button else { continue }
            let symbol = sample.symbol(for: metric), figure = sample.menuBarFigure(for: metric)
            if let shown = statusShown[metric], shown.symbol == symbol, shown.figure == figure { continue }
            statusShown[metric] = (symbol, figure)
            button.image = statusSymbol(symbol, metric)
            button.attributedTitle = NSAttributedString(string: figure, attributes: [.font: Self.statusFont])
        }
    }

    private func pace(_ sample: MonitorSample) {
        if let last = paced.last {
            // The first sample has no rate yet: the next one takes its place at once.
            if paced.count == 1, last.cpu == nil { paced = [] } else if abs(sample.date.timeIntervalSince(last.date)) < Self.pace - 0.5 { return }
        }
        paced.append(sample)
        if paced.count > Self.pacedLength { paced.removeFirst(paced.count - Self.pacedLength) }
    }

    private static let pace: TimeInterval = 5
    /// A minute, the longest graph, and the point that leaves it.
    private static let pacedLength = 14

    /// The system's own process list, which the menu and Settings both open.
    public static func openActivityMonitor() {
        NSWorkspace.shared.openApplication(at: URL(filePath: "/System/Applications/Utilities/Activity Monitor.app"),
                                           configuration: .init())
    }

    private func statusSymbol(_ name: String, _ metric: Metric) -> NSImage? {
        if let image = statusSymbols[name] { return image }
        let image = NSImage(systemSymbolName: name, accessibilityDescription: String(localized: metric.title))?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        statusSymbols[name] = image
        return image
    }
}
