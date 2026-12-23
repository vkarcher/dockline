#if DEBUG
import AppKit
import SwiftUI

/// The music and weather widgets with made-up data, as `--render-media <folder>` saves them.
enum MediaRenders {
    static func run(into directory: URL) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let widgets = DockWidgets(monitor: Monitor(), historyFolder: directory.appending(path: "history"))
        widgets.options.isSample = true
        widgets.showSamples()
        showWeather(widgets.weather)
        for dark in [true, false] {
            let suffix = dark ? "dark" : "light"
            func save(_ widget: DockWidget, _ level: DrawerLevel, _ name: String, query: String? = nil) {
                let view = VStack(spacing: -DockWidgetMetrics.drawerMargin - DockDrawerController.sink + DockWidgetMetrics.drawerGap) {
                    DockWidgetsRenders.drawer(widgets, widget, level, name, query: query).view
                    DockWidgetTile(widget: widget, height: 48) {} content: {
                        DockWidgetContent(widgets: widgets, placement: .init(widget: widget, side: .left, form: .full))
                    }
                    .frame(width: DockWidgetMetrics.fullWidth, height: 48).padding(.bottom, 20)
                    .environment(\.drawsFlatSurfaces, true)
                }
                OffscreenRenders.save(view, "\(name)-\(suffix)", dark: dark, into: directory)
            }
            save(.weather, .glance, "weather-glance")
            for page in WeatherPage.allCases {
                widgets.options.weatherPage = page
                save(.weather, .full, "weather-\(page)")
            }
            widgets.music.showNothing()
            save(.music, .glance, "music-glance-idle")
            for page in MusicPage.allCases {
                widgets.options.musicPage = page
                save(.music, .full, "music-\(page)")
            }
            save(.music, .full, "music-search-empty", query: "")
            save(.music, .full, "music-search", query: "in")
            widgets.showSamples()
            showWeather(widgets.weather)
            save(.music, .glance, "music-glance-playing")
            let tiles = HStack { ForEach([DockWidget.weather, .music]) { widget in
                DockWidgetTile(widget: widget, height: 48) {} content: {
                    DockWidgetContent(widgets: widgets, placement: .init(widget: widget, side: .left, form: .compact))
                }
                .frame(width: 48, height: 48)
            } }
            OffscreenRenders.save(tiles.padding(20).environment(\.drawsFlatSurfaces, true), "tiles-\(suffix)", dark: dark, into: directory)
        }
    }

    private static func showWeather(_ weather: WeatherService) {
        // A zone where it is noon now, so that every render shows the same hours.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var offset = 12 - calendar.component(.hour, from: .now)
        if offset < -11 { offset += 24 }
        let zone = TimeZone(secondsFromGMT: offset * 3600) ?? .gmt
        calendar.timeZone = zone
        let today = calendar.startOfDay(for: .now), noon = today + 12 * 3600
        let hours = (0..<30).map { index -> WeatherReport.Hour in
            let temperature: Double = index == 0 ? 8.4 : 8 + 2 * sin(Double(index) / 3)
            return WeatherReport.Hour(date: noon + Double(index) * 3600, temperature: temperature, code: index == 0 ? 3 : 2, isDay: true, rain: 0)
        }
        let codes = [61, 61, 63, 45, 3, 0, 71], rain = [35, 75, 85, 10, 20, 0, 60]
        let ranges = [(4.96, 8.23), (5.94, 9.98), (7, 8.6), (7, 10.45), (3.5, 7), (4, 9), (5, 8)]
        let days = codes.indices.map { index in
            WeatherReport.Day(date: today + Double(index) * 86400, code: codes[index], low: ranges[index].0, high: ranges[index].1,
                              sunrise: today + 8 * 3600 + 19 * 60, sunset: today + 16 * 3600 + 37 * 60, rain: rain[index])
        }
        weather.show(WeatherReport(date: .now, temperature: 7.2, feelsLike: 5, humidity: 85, wind: 6, windDirection: 270, ultraviolet: 1, pressure: 1015,
                                   code: 3, isDay: true, hours: hours, days: days, timeZone: zone.identifier),
                     at: WeatherPlace(name: "Paris", detail: "Île-de-France, France", latitude: 48.9, longitude: 2.4))
    }

    static let catalog: MusicCatalog = {
        let songs: [(String, String, String)] = [
            ("Morning Tide", "Nora Vale, The Lanterns & Milo Reed", "Morning Tide - Single"), ("PAPER ENGINES", "GLASS HARBOUR", "NORTHERN LINES"),
            ("If It Rains Today", "Oak & Pine & Juno", "If It Rains Today - Single"), ("Second Floor (feat. Iris)", "K-14", "Second Floor (feat. Iris) - Single"),
            ("Static", "GLASS HARBOUR", "Long Exposure"), ("Always Half Awake", "Nora Vale", ""), ("Drive Me Back", "Anton Lindqvist", "Drive Me Back (incl. Late Night Remix)"),
            ("Slow Machines", "GLASS HARBOUR", "First Light"), ("Instant Summer", "Les Horizons", "Collected Evenings"),
        ]
        let entries = songs.enumerated().map { index, song in
            MusicCatalog.Entry(song: MusicSong(id: UInt64(index + 1), title: song.0, artist: song.1, album: song.2), albumID: UInt64(index + 1),
                               played: Date(timeIntervalSince1970: Double(100 - index)), added: Date(timeIntervalSince1970: Double(index)), hasCover: index != 5)
        }
        let all = entries.map(\.song)
        return MusicCatalog(playlists: ["Playlist de route", "Matins calmes", "Concentration", "Morceaux préférés", "Soir", "Sport", "Travail"].enumerated().map {
            MusicCollection(kind: .playlist, id: "\($0)", title: $1, detail: "\(24 + $0) titres", cover: UInt64($0 + 1), songs: all)
        }, entries: entries)
    }()

    static let covers: [UInt64: CGImage] = {
        let colors: [NSColor] = [.systemPink, .systemIndigo, .systemYellow, .systemTeal, .systemRed, .systemBrown, .systemMint, .systemPurple]
        return Dictionary(uniqueKeysWithValues: (1...9).compactMap { index in
            NSImage(size: NSSize(width: 56, height: 56), flipped: false) { rect in
                NSGradient(starting: colors[index % 8], ending: colors[(index + 3) % 8])?.draw(in: rect, angle: 60)
                return true
            }.cgImage(forProposedRect: nil, context: nil, hints: nil).map { (UInt64(index), $0) }
        })
    }()
}

enum MediaSelfCheck {
    static func run() {
        let names: Set = ["Nora Vale", "Nora Vale, Milo Reed & X", "Oak, Pine & Ash", "Oak & Pine"]
        precondition(MusicCatalog.leadArtist("Nora Vale, Milo Reed & X", among: names) == "Nora Vale", "a guest does not make an artist")
        precondition(MusicCatalog.leadArtist("Oak, Pine & Ash", among: names) == "Oak, Pine & Ash", "a band's name stays whole")
        let catalog = MediaRenders.catalog
        precondition(catalog.recents.first?.title == "Morning Tide" && catalog.artists.first?.title == "Nora Vale", "heard last, first")
        precondition(catalog.artists.first { $0.title == "GLASS HARBOUR" }?.songs.count == 3, "an artist's songs together")
        precondition(catalog.added.first?.title == "Collected Evenings" && catalog.albums.contains { $0.title == "Album inconnu" && $0.detail.isEmpty }, "added last, first")
        precondition(NSAppleEventDescriptor.persistentID(0xAB) == "00000000000000AB", "sixteen digits")
        let song = NSAppleEventDescriptor.first("cTrk", persistentID: 1, of: .element("cLiP", at: 1, of: .null()))
        let filter = song.forKeyword(fourCC("from"))
        precondition(song.descriptorType == fourCC("obj ") && filter?.forKeyword(fourCC("seld"))?.descriptorType == fourCC("cmpd"), "a song by its identifier")
        precondition(RepeatMode.off.next == .all && RepeatMode.all.next == .one && RepeatMode.one.next == .off, "off, all, one")
        precondition(WeatherReport.celsius(-0.4) == "0\u{A0}°C" && WeatherReport.number(7.6) == "8", "temperatures")
    }
}
#endif
