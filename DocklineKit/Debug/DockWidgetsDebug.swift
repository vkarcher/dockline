#if DEBUG
import AppKit
import BatterySources
import SwiftUI

/// The pure rules of the Dock widgets, checked by `--self-check`.
enum DockWidgetsSelfCheck {
    static func run() {
        layout()
        stats()
        batteries()
        music()
        calendar()
        weather()
        DockCompleteSelfCheck.run()
    }

    private static func layout() {
        precondition(DockLayout.fitting([116, 280, 116], spacing: 8, into: 495) == [0, 1], "the third no longer fits")
        precondition(DockLayout.fitting([280, 280, 116], spacing: 8, into: 420) == [0, 2], "a small one takes the room a big one left")
        precondition(DockLayout.fitting([116], spacing: 8, into: 0).isEmpty, "no room, no widget")
        let screen = CGRect(x: 0, y: 0, width: 2056, height: 1329)
        let bottom = DockGeometry(frame: CGRect(x: 504, y: 5, width: 1048, height: 48), screen: screen, edge: .bottom)
        precondition(bottom.strip(.left).maxX == 494 && bottom.strip(.right).minX == 1562, "the strips stop beside the Dock")
        precondition(bottom.isInPlace, "a Dock on screen shows")
        var away = bottom
        away.frame.origin.y = -48
        precondition(!away.isInPlace, "a full-screen space pushes the Dock below the screen")
        precondition(bottom.descent(to: away.frame) == 53 && bottom.descent(to: bottom.frame) == nil, "the widgets follow it, down to the edge of the screen")
        precondition(DockGeometry.plate(CGRect(x: 504, y: 10, width: 1048, height: 48), onLineOf: CGRect(x: 507, y: 5, width: 36, height: 60), edge: .bottom)
                     == bottom.frame, "on the line of its tiles")
        let left = DockGeometry(frame: CGRect(x: 5, y: 300, width: 48, height: 700), screen: screen, edge: .left)
        precondition(left.strip(.left).minX > left.frame.maxX && left.strip(.right).minX > left.strip(.left).maxX, "a side Dock is cleared")
        let saved = [DockWidgetPlacement(widget: .music, side: .left, form: .compact), .init(widget: .music, side: .right, form: .full)]
        let completed = DockWidgetPlacement.completed(saved)
        precondition(completed.count == DockWidgetPlacement.standard.count && completed.first == saved.first, "each widget once, saved ones first")
        precondition(DockWidgetPlacement.completed([.hosted(.vpn)]).contains(.hosted(.vpn)), "a widget the app brought keeps its place")
        func joined(_ length: CGFloat) -> DockWidgetPlacement? {
            DockLayout.joined(DockWidgetPlacement.standard.filter { $0.widget != .weather }, by: .scenes, isAvailable: { _ in true }) { DockLayout.fitted($0.filter(\.isShown), height: 48, lengths: [.left: length, .right: length]).laidOut }.last
        }
        precondition(joined(600) == .hosted(.scenes) && joined(350)?.isShown == false, "a new one joins the side with fewer, and waits rather than shrink another")
    }

    private static func stats() {
        let record = StatsRecord(minute: 29_800_000, values: [0.5, .nan, 0.25, 0.9, 1, 2, 3, 4, 0.3])
        let data = record.data
        precondition(data.count == StatsRecord.byteCount, "record size")
        let read = StatsRecord.parse(data + data + data.prefix(7))
        precondition(read.count == 2 && read[0].minute == record.minute && read[0][.cpu] == 0.5 && read[0][.memory] == nil, "round trip")
        precondition(StatsRecord.parse(Data([1, 2, 3])).isEmpty, "a file cut short reads as empty")
        let minutes = (0..<240).map { StatsRecord(minute: UInt32($0), values: Array(repeating: Float($0 % 2), count: 9)) }
        let buckets = StatsRecord.buckets(minutes, from: 0, minutes: 240, count: 120)
        precondition(buckets.count == 120 && buckets[5].minute == 10 && buckets[5][.up] == 0.5, "two minutes averaged per bucket")

        // An evening, two upkeep wakes in the night, then two minutes since the lid opened.
        let night = [Array(1000..<1200), [1260, 1261], [1320, 1321], [1500, 1501]].joined().map { StatsRecord(minute: UInt32($0), values: Array(repeating: 0, count: 9)) }
        let hour = StatsPeriod.joined(StatsPeriod.uses(night), minutes: 60)
        precondition(StatsPeriod.uses(night).map(\.count) == [200, 2], "upkeep wakes are not use, the last stretch is")
        precondition(hour.records.map(\.minute) == Array(1442...1501) && hour.sleeps == [.init(minute: 1500, shift: 300)], "an hour of use, the night cut out")
        precondition(hour.date(of: 1501).timeIntervalSince1970 == 1501 * 60 && hour.date(of: 1499).timeIntervalSince1970 == 1199 * 60, "each minute keeps its real time")
        precondition(StatsPeriod.joined([], minutes: 60) == StatsPeriod(), "nothing recorded yet")

        let rule = StatsAlertRule(subject: .cpu, threshold: 0.8, holdSeconds: 30, isOn: true)
        var tracker = StatsAlertTracker()
        let start = Date(timeIntervalSince1970: 0)
        precondition(!tracker.evaluate(rule, value: 0.9, at: start), "not before the hold")
        precondition(tracker.evaluate(rule, value: 0.9, at: start + 30), "after the hold")
        precondition(!tracker.evaluate(rule, value: 0.9, at: start + 60), "once per crossing")
        precondition(!tracker.evaluate(rule, value: 0.1, at: start + 62) && !tracker.evaluate(rule, value: 0.9, at: start + 64), "a new hold")
        precondition(tracker.evaluate(rule, value: 0.9, at: start + 94), "a second crossing")
        precondition(!tracker.evaluate(rule, value: nil, at: start + 96) && !tracker.evaluate(rule, value: rule.threshold - 0.01, at: start + 98)
                     && !tracker.evaluate(rule, value: 0.9, at: start + 140), "hovering at the threshold is one crossing")
    }

    private static func batteries() {
        // Trimmed from a real `system_profiler -json SPBluetoothDataType` on macOS 27.3.
        let report = Data("""
        {"SPBluetoothDataType": [{"device_connected": [
          {"AirPods Pro 2": {"device_address": "A", "device_batteryLevelCase": "49\u{A0}%", "device_batteryLevelLeft": "100\u{A0}%",
            "device_batteryLevelRight": "98\u{A0}%", "device_minorType": "Headphones"}},
          {"Magic Trackpad ": {"device_address": "B", "device_batteryLevelMain": "72 %", "device_minorType": "Magic Trackpad"}},
          {"JBL Flip 5": {"device_address": "C", "device_minorType": "Speaker"}},
          {"Stylet": {"device_address": "0A:1B:2C:3D:4E:5F", "device_batteryLevelMain": "40 %"}}],
          "device_not_connected": [{"AirPods Max": {"device_batteryLevelMain": "10 %"}}]}]}
        """.utf8)
        func parsed(_ report: Data) -> [DeviceBattery] {
            DeviceBattery.grouped(BluetoothBatterySource.devices(from: report, at: .now))
        }
        let devices = parsed(report)
        precondition(devices.map(\.name) == ["AirPods Pro 2", "Magic Trackpad", "Stylet", "AirPods Max"], "devices with a level only, connected or heard nearby")
        precondition(devices[0].lowest == 98 && devices[0].levels.count == 3 && devices[0].symbol == "airpods.pro", "the case does not count")
        precondition(devices.map(\.id) == ["A", "B", "0A:1B:2C:3D:4E:5F", "AirPods Max"], "the identifiers the owner's names are kept under")
        let phone = DeviceBattery.grouped([Device(id: "00008150-0A1B", name: "iPhone", kind: .iPhone, level: 100, isCharging: false, isPluggedIn: true, updatedAt: .distantPast, connection: .wifi)])
        precondition(phone.first?.id == "00008150-0A1B" && phone.first?.isCharging == true && phone.first?.readAt == .distantPast, "a phone keeps its identifier and the date of its level")
        precondition(parsed(Data("[]".utf8)).isEmpty, "garbage reads as nothing")
    }

    private static func music() {
        let start = Date(timeIntervalSince1970: 0)
        let info: [AnyHashable: Any] = ["Name": "Titre", "Player State": "Playing", "Total Time": 200_000]
        let track = NowPlaying(app: .music, info: info, date: start)
        precondition(track?.duration == 200 && track?.isPlaying == true && track?.artist == "", "Music's notification")
        precondition(track?.position(at: start + 30) == 30 && track?.position(at: start + 900) == 200, "carried on, up to the end")
        precondition(NowPlaying(app: .spotify, info: ["Player State": "Stopped"], date: start) == nil, "stopped shows nothing")
        precondition(NowPlaying.clock(187) == "3:07" && NowPlaying.clock(3765) == "1:02:45", "clock")
    }

    private static func calendar() {
        precondition(VideoCall.link(in: [nil, "Salle 3", "Rejoindre : https://us02web.zoom.us/j/123?pwd=a."])?.host() == "us02web.zoom.us", "link in notes")
        precondition(VideoCall.link(in: ["https://zoom.us.example.com/j/1", "http://zoom.us/j/1", "https://zoom.us"]) == nil, "look-alikes refused")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris") ?? .gmt
        calendar.firstWeekday = 2
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 9)) ?? .now
        precondition(CalendarEvent.countdown(to: now + 11.2 * 60, from: now, calendar: calendar) == "dans 12 min", "minutes round up")
        precondition(CalendarEvent.countdown(to: now + 125 * 60, from: now, calendar: calendar) == "dans 2 h 05", "hours")
        precondition(CalendarEvent.countdown(to: now - 60, from: now, calendar: calendar) == "maintenant", "under way")
        let grid = MonthGrid(containing: now, calendar: calendar)
        precondition(grid.days.count == 35 && calendar.component(.day, from: grid.days[0]) == 30, "December 2026 starts on a Tuesday")
    }

    private static func weather() {
        let place = WeatherPlace(name: "Paris", detail: "", latitude: 48.8566, longitude: 2.3522)
        precondition(place.latitude == 48.9 && place.longitude == 2.4, "one decimal only leaves the Mac")
        let report = WeatherReport.parse(Data("""
        {"timezone": "Europe/Paris", "current": {"time": 1, "interval": 900, "temperature_2m": -0.4, "apparent_temperature": -3.2,
         "relative_humidity_2m": 81, "wind_speed_10m": 12.3, "wind_direction_10m": 225, "pressure_msl": 1015.2, "uv_index": 1.4, "weather_code": 61, "is_day": 1},
         "hourly": {"time": [0, 3600, 7200], "temperature_2m": [1, null, 3], "weather_code": [0, 1, 2], "is_day": [0, 0, 1],
                    "precipitation_probability": [0, 10, null]},
         "daily": {"time": [0], "weather_code": [3], "temperature_2m_max": [6.6], "temperature_2m_min": [-1.5], "precipitation_probability_max": [40], "sunrise": [100], "sunset": [200]}}
        """.utf8))
        precondition(report?.hours.count == 2 && report?.days.count == 1 && report?.days.first?.rain == 40, "missing hours are skipped")
        precondition(WeatherReport.compass(225) == "SO" && WeatherReport.compass(350) == "N", "compass")
        precondition(WeatherReport.degrees(-0.4) == "0°", "no negative zero")
        precondition(report?.hours(from: Date(timeIntervalSince1970: 3700), count: 5).count == 1, "past hours leave")
        precondition(WeatherReport.parse(Data("{}".utf8)) == nil, "garbage must fail")
    }
}

/// Sample data for offscreen renders, so no permission and no network are needed.
extension DockWidgets {
    private var sampleCover: CGImage? {
        NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(starting: .systemPink, ending: .systemIndigo)?.draw(in: rect, angle: 60)
            return true
        }.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    static let sampleBatteries = [
        DeviceBattery(id: "mac", name: "MacBook Pro", symbol: "laptopcomputer", levels: [.init(part: .main, value: 69)], isCharging: true),
        DeviceBattery(id: "A", name: "AirPods Pro 2", symbol: "airpods.pro",
                      levels: [.init(part: .left, value: 100), .init(part: .right, value: 98), .init(part: .chargingCase, value: 49)]),
        DeviceBattery(id: "B", name: "Magic Trackpad", symbol: "rectangle.and.hand.point.up.left", levels: [.init(part: .main, value: 14)]),
    ]

    func showSamples() {
        let now = Date.now
        batteries.show(Self.sampleBatteries)
        music.show(NowPlaying(app: .music, title: "Un titre plutôt long qui déborde", artist: "Artiste", album: "Album", duration: 214,
                              isPlaying: true, position: 74, date: now), artwork: sampleCover)
        music.library.show(MediaRenders.catalog, covers: MediaRenders.covers)
        for minute in 0..<(60 * 24) where !(1000..<1415).contains(minute) {
            let wave = sin(Double(minute) / 40) * 0.5 + 0.5
            history.add(StatsRecord(minute: UInt32(now.timeIntervalSince1970 / 60) - UInt32(1440 - minute),
                                    values: [0.1 + 0.5 * wave, 0.6 + 0.1 * wave, 0.4, 0.6, 5e6 * wave, 2e6 * wave, 3e6 * wave, 4e5, 0.2].map(Float.init)))
        }
        let track = music.track
        if let track {
            music.lyrics.show(.synced((0..<12).map { .init(time: Double($0) * 18, text: "Une ligne de paroles, la \($0 + 1)e du morceau") }), of: track)
        }
        usages.show([
            AppUsage(id: "/Applications/Safari.app", name: "Safari", cpu: 0.061, memory: 1.42e9, power: 3.2),
            AppUsage(id: "/System/WindowServer", name: "WindowServer", cpu: 0.084, memory: 6.1e8),
            AppUsage(id: "/Applications/Photos.app", name: "Photos", cpu: 0.012, memory: 5.1e8, power: 1.9),
            AppUsage(id: "/Applications/Chess.app", name: "Chess", cpu: nil, memory: 2.2e8, power: 0.6),
        ])
        agenda.show([
            CalendarEvent(id: "1", title: "Point d’équipe", start: now + 12 * 60, end: now + 42 * 60, isAllDay: false,
                          color: CGColor(red: 0.2, green: 0.5, blue: 1, alpha: 1), location: "", callURL: URL(string: "https://zoom.us/j/1"),
                          guests: ["Sara Adams", "Peter Chen", "Camille Hugo"]),
            CalendarEvent(id: "2", title: "Dentiste", start: now + 200 * 60, end: now + 230 * 60, isAllDay: false,
                          color: CGColor(red: 1, green: 0.6, blue: 0.1, alpha: 1), location: "12 rue des Lilas", callURL: nil),
        ])
        let hours = (0..<30).map { WeatherReport.Hour(date: now + Double($0) * 3600, temperature: 4 + Double($0 % 7), code: [0, 2, 3, 61][$0 % 4], isDay: $0 % 12 < 8, rain: 10) }
        let days = (0..<7).map { WeatherReport.Day(date: now + Double($0) * 86400, code: [0, 2, 61, 71, 95, 3, 45][$0], low: Double($0) - 2, high: Double($0) + 5, sunrise: now, sunset: now + 28_800) }
        weather.show(WeatherReport(date: now, temperature: 4.2, feelsLike: 1, humidity: 81, wind: 12, windDirection: 225, ultraviolet: 1, pressure: 1015, code: 2, isDay: true, hours: hours, days: days,
                                   timeZone: TimeZone.current.identifier),
                     at: WeatherPlace(name: "Paris", detail: "Île-de-France, France", latitude: 48.9, longitude: 2.4))
    }
}

/// The bar and every drawer, as `--render-dock <folder>` saves them.
enum DockWidgetsRenders {
    private static let drawn = DockWidget.allCases.filter { !DockWidget.hosted.contains($0) }

    static func views(_ widgets: DockWidgets) -> [(name: String, view: AnyView)] {
        let sizes = VStack(alignment: .leading, spacing: 12) {
            ForEach([26, 36, 48, 53, 60, 80, 110], id: \.self) { height in
                let size = DockBarSize(height: height)
                HStack(spacing: DockWidgetMetrics.spacing) {
                    ForEach(DockWidgetForm.allCases) { form in
                        ForEach(drawn) { widget in
                            DockWidgetTile(widget: widget, height: height) {} content: {
                                DockWidgetContent(widgets: widgets, placement: .init(widget: widget, side: .left, form: form))
                                    .environment(\.dockScale, size.scale(form))
                            }
                            .frame(width: size.width(form), height: height)
                        }
                    }
                }
            }
        }
        let row = VStack(alignment: .leading, spacing: 12) {
            ForEach(DockWidgetForm.allCases) { form in
                HStack(spacing: DockWidgetMetrics.spacing) {
                    ForEach(drawn) { widget in
                        DockWidgetTile(widget: widget, height: 48) {} content: {
                            DockWidgetContent(widgets: widgets, placement: .init(widget: widget, side: .left, form: form))
                        }
                        .frame(width: DockBarSize().width(form), height: 48)
                    }
                }
            }
        }
        return [("dock-bar", AnyView(row.padding(20).environment(\.drawsFlatSurfaces, true))),
                ("dock-sizes", AnyView(sizes.padding(20).environment(\.drawsFlatSurfaces, true)))]
            + drawn.flatMap { widget in widget.levels.map { drawer(widgets, widget, $0, "\(widget.rawValue)-\($0.rawValue)") } }
    }

    /// Every page of the full drawers, one after the other: each page is an option of the widgets, set by `prepare`.
    static let pages: [(name: String, widget: DockWidget, prepare: (DockWidgetOptions) -> Void)] =
        StatsPage.allCases.dropFirst().map { page in ("stats-\(page)", .stats, { $0.statsPage = page }) }
        + WeatherPage.allCases.dropFirst().map { page in ("weather-\(page)", .weather, { $0.weatherPage = page }) }
        + [("calendar-month", .calendar, { $0.calendarPage = .month })]
        + MusicPage.allCases.dropFirst().map { page in ("music-\(page)", .music, { $0.musicPage = page }) }

    static func drawer(_ widgets: DockWidgets, _ widget: DockWidget, _ level: DrawerLevel, _ name: String, query: String? = nil) -> (name: String, view: AnyView) {
        let presentation = DockDrawerPresentation(level: level)
        presentation.isOpen = true
        presentation.query = query
        return ("dock-drawer-\(name)", AnyView(DockDrawerView(widgets: widgets, widget: widget, presentation: presentation)
            .environment(\.drawsFlatSurfaces, true)))
    }

    /// The rows of a queue, which come from Music itself in the drawer.
    static let trackRows = AnyView(QueueList(tracks: (1...9).map { .init(id: "\($0)", title: "Un titre de la file, numéro \($0)", artist: "Artiste") })
        .frame(width: DockWidgetMetrics.fullWidth, height: 170))
}
#endif
