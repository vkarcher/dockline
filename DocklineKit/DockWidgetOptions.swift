import Foundation
import Observation

/// Each widget's own options, stored one key each.
@Observable
public final class DockWidgetOptions {
    /// What the compact stats widget graphs.
    var graphed: StatsRecord.Field { didSet { store(graphed.rawValue, "stats.graphed") } }
    /// A second graph beside it, in the full widget only.
    var secondGraphed: StatsRecord.Field? { didSet { store(secondGraphed?.rawValue, "stats.second") } }
    var showsLabel: Bool { didSet { store(showsLabel, "stats.label") } }
    /// Seconds of the compact graph.
    var graphSeconds: Int { didSet { store(graphSeconds, "stats.seconds") } }
    var historyRange: StatsRange { didSet { store(historyRange.rawValue, "stats.range") } }
    public internal(set) var batteries: BatteryPreferences {
        didSet {
            store(try? JSONEncoder().encode(batteries), "batteries.devices")
            batteriesDidChange?()
        }
    }
    @ObservationIgnored var batteriesDidChange: (() -> Void)?
    /// The widgets whose drawer opens in full at once.
    private(set) var opensFull: Set<String> { didSet { store(opensFull.sorted(), "opensFull") } }
    var idleMusic: IdleMusic { didSet { store(idleMusic.rawValue, "music.idle") } }

    // The page each drawer was left on.
    var statsPage: StatsPage { didSet { store(statsPage.rawValue, "stats.page") } }
    /// Where the activity window was left.
    var activityPage: StatsPage { didSet { store(activityPage.rawValue, "activity.page") } }
    /// Nil shows the last minute, live.
    var activityRange: StatsRange? { didSet { store(activityRange?.rawValue ?? "live", "activity.range") } }
    var weatherPage: WeatherPage { didSet { store(weatherPage.rawValue, "weather.page") } }
    var batteriesPage: BatteriesPage { didSet { store(batteriesPage.rawValue, "batteries.page") } }
    var musicPage: MusicPage { didSet { store(musicPage.rawValue, "music.page") } }
    /// Not kept: the calendar always opens on its brief.
    var calendarPage = CalendarPage.brief

    init() {
        let defaults = UserDefaults.standard
        func stored<T>(_ name: String, as type: T.Type = T.self) -> T? { defaults.object(forKey: Self.key(name)) as? T }
        func choice<T: RawRepresentable>(_ name: String, _ standard: T) -> T {
            stored(name, as: T.RawValue.self).flatMap { T(rawValue: $0) } ?? standard
        }
        graphed = choice("stats.graphed", .memory)
        secondGraphed = stored("stats.second", as: Int.self).flatMap(StatsRecord.Field.init(rawValue:))
        showsLabel = stored("stats.label") ?? true
        graphSeconds = stored("stats.seconds") ?? 30
        historyRange = choice("stats.range", .hour)
        batteries = stored("batteries.devices", as: Data.self).flatMap { try? JSONDecoder().decode(BatteryPreferences.self, from: $0) } ?? .init()
        opensFull = Set(stored("opensFull", as: [String].self) ?? [DockWidget.calendar, .music, .stats].map(\.rawValue))
        idleMusic = choice("music.idle", .keep)
        statsPage = choice("stats.page", .overview)
        activityPage = choice("activity.page", .cpu)
        activityRange = StatsRange(rawValue: stored("activity.range") ?? StatsRange.hour.rawValue)
        weatherPage = choice("weather.page", .now)
        batteriesPage = choice("batteries.page", .power)
        musicPage = choice("music.page", .upNext)
    }

    func firstLevel(of widget: DockWidget) -> DrawerLevel { opensFull.contains(widget.rawValue) ? .full : .glance }

    func setFirstLevel(_ level: DrawerLevel, of widget: DockWidget) {
        if level == .full { opensFull.insert(widget.rawValue) } else { opensFull.remove(widget.rawValue) }
    }

    private static func key(_ name: String) -> String { "dockWidgets.\(name)" }
    /// Nil removes the key.
    private func store(_ value: Any?, _ name: String) {
        #if DEBUG
        guard !isSample else { return }
        #endif
        UserDefaults.standard.set(value, forKey: Self.key(name))
    }

    #if DEBUG
    /// The offscreen renders open every page without touching the owner's choices.
    @ObservationIgnored var isSample = false
    #endif
}

/// What becomes of the music widget when nothing plays.
nonisolated enum IdleMusic: String, CaseIterable, Identifiable {
    case keep, compact, hide

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .keep: "Le garder"
        case .compact: "Le réduire"
        case .hide: "Le masquer"
        }
    }
}
