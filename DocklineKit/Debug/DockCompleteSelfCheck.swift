#if DEBUG
import Foundation

/// The pure rules of the drawers' two levels and of what they hold, checked by `--self-check`.
enum DockCompleteSelfCheck {
    static func run() {
        levels()
        processes()
        music()
        batteries()
        calendar()
        weather()
        permissions()
    }

    private static func levels() {
        let both = DrawerLevel.allCases
        precondition(DrawerLevel.afterClick(on: nil, first: .glance, levels: both) == .glance, "first click, a glance")
        precondition(DrawerLevel.afterClick(on: .glance, first: .glance, levels: both) == .full, "second click, everything")
        precondition(DrawerLevel.afterClick(on: .full, first: .glance, levels: both) == .glance, "third click, the glance again")
        precondition(DrawerLevel.afterClick(on: nil, first: .full, levels: both) == .full
                     && DrawerLevel.afterClick(on: .full, first: .full, levels: both) == nil, "set to open in full, then closes")
        precondition(DrawerLevel.afterClick(on: nil, first: .full, levels: [.glance]) == .glance
                     && DrawerLevel.afterClick(on: .glance, first: .glance, levels: [.glance]) == nil, "one level opens then closes")

        let placements = [DockWidgetPlacement(widget: .music, side: .left, form: .full), .init(widget: .stats, side: .left, form: .full),
                          .init(widget: .weather, side: .right, form: .compact), .init(widget: .calendar, side: .left, form: .full)]
        let width: (DockWidgetPlacement) -> CGFloat = { $0.form == .full ? 280 : 48 }
        let arranged = DockLayout.arranged(placements, lengths: [.left: 300, .right: 340], spacing: 8, width: width)
        precondition(arranged.laidOut[.left]?.map(\.widget) == [.music] && arranged.laidOut[.right]?.map(\.widget) == [.weather, .stats], "one crosses")
        precondition(arranged.leftOut == [.calendar], "no room on either side")

        let tall = DockBarSize(height: 96, holding: placements, lengths: [.left: 1220, .right: 600])
        precondition(tall.fullWidth == 400 && tall.width(placements.filter { $0.side == .left }) == 1220 && tall.scale(.compact) == 2, "three full widgets share the room")
        precondition(DockBarSize(height: 24, holding: placements, lengths: [.left: 1220, .right: 600]).fullWidth == 140, "a small Dock has small widgets")
        precondition(DockBarSize(height: 96, holding: placements, lengths: [.left: 500, .right: 600]).fullWidth == 280, "never narrower than the drawer")
        let tight = DockLayout.fitted(placements, height: 48, lengths: [.left: 420, .right: 100])
        precondition(tight.leftOut.isEmpty && tight.laidOut[.left]?.map(\.form) == [.full, .compact, .compact], "compact rather than gone")
        let crowded = [DockWidgetPlacement(widget: .weather, side: .left, form: .compact), .init(widget: .stats, side: .right, form: .full),
                       .init(widget: .batteries, side: .right, form: .compact), .init(widget: .music, side: .right, form: .compact)]
        let own = DockLayout.fitted(crowded, height: 48, lengths: [.left: 545, .right: 200])
        precondition(own.laidOut[.right]?.map(\.form) == [.compact, .compact, .compact] && own.laidOut[.left]?.count == 1, "compact on its own side rather than across")

        func settled(_ widget: DockWidget, room: CGFloat = 200, _ change: (inout DockWidgetPlacement) -> Void) -> (form: DockWidgetForm?, side: DockSide?, notice: RoomNotice?) {
            var order = crowded
            for index in order.indices where order[index].widget == widget { change(&order[index]) }
            let result = DockLayout.settled(order, changing: widget, from: crowded) { DockLayout.fitted($0.filter(\.isShown), height: 48, lengths: [.left: room, .right: 200]).laidOut }
            let placed = result.order.first { $0.widget == widget }
            return (placed?.form, placed?.side, result.notice)
        }
        precondition(settled(.stats, room: 545) { $0.side = .left } == (.full, .left, nil), "room for a full one")
        precondition(settled(.stats) { $0.side = .left } == (.compact, .left, .compact(.left)), "it moves, smaller")
        precondition(settled(.stats, room: 100) { $0.side = .left } == (.full, .right, .refused(.left)), "it stays where it was")
        precondition(settled(.music) { $0.form = .full } == (.compact, .right, .refused(.right)), "no room to grow")
        precondition(settled(.stats) { $0.form = .compact } == (.compact, .right, nil), "always free to shrink, on a side too full")
        precondition(settled(.stats) { $0.isShown = false }.notice == nil, "always free to go")
        let pushing = DockLayout.settled(crowded.map { $0.widget == .weather ? .init(widget: .weather, side: .right, form: .compact) : $0 }, changing: .weather, from: crowded) {
            DockLayout.fitted($0, height: 48, lengths: [.left: 545, .right: 170]).laidOut
        }
        precondition(pushing.notice == .refused(.right), "it pushes no other widget across the Dock")
        var hidden = crowded
        hidden[2].isShown = false
        let back = DockLayout.settled(crowded, changing: .batteries, from: hidden) { DockLayout.fitted($0.filter(\.isShown), height: 48, lengths: [.left: 200, .right: 200]).laidOut }
        precondition(back.notice == nil, "back beside a full widget the Dock already shows compact")
    }

    private static func processes() {
        // Trimmed from a real `ps -axo pid=,time=,rss=,comm=` on macOS 27.3.
        let chrome = "/Applications/Google Chrome.app/Contents"
        let before = ProcessReading.parse(Data("""
          503 249:58.00 338112 /usr/libexec/mds_stores
        20040   0:12.00 100 \(chrome)/MacOS/Google Chrome
        20041   0:01.00 200 \(chrome)/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper
        broken line
        """.utf8))
        precondition(before.count == 3 && before[0].time == 249 * 60 + 58 && before[0].memory == 338112 * 1024, "three columns and a path")
        let after = [ProcessReading(pid: 20040, time: 14, memory: 1000, path: before[1].path), .init(pid: 20041, time: 3, memory: 2000, path: before[2].path),
                     .init(pid: 503, time: 5, memory: 1, path: "/usr/bin/other")]
        let usages = AppUsage.usages(from: before, to: after, elapsed: 2, cores: 4) { ProcessOwner.bundlePath(of: $0.path) ?? $0.path }
        let browser = usages.first { $0.name == "Google Chrome" }
        precondition(usages.count == 2 && browser?.cpu == 0.5 && browser?.memory == 3000, "helpers count with their app, over every core")
        precondition(usages.first { $0.name == "other" }?.cpu == nil, "a pid given again is a new process")
        let (early, late) = (ProcessReading(pid: 7, time: 1, memory: 1, path: "/a", energy: 10), ProcessReading(pid: 7, time: 2, memory: 1, path: "/a", energy: 16))
        precondition(AppUsage.usages(from: [early], to: [late], elapsed: 2, cores: 1) { $0.path }.first?.power == 3, "six joules in two seconds are three watts")
        let charging = PowerDraw(load: 12_000, cable: 40_000, charger: 96, minutesLeft: 65_535, isPluggedIn: true), weak = PowerDraw(load: 30_000, cable: 20_000, charger: 20, minutesLeft: 90, isPluggedIn: true)
        precondition(charging?.charge == 28 && charging?.discharge == 0 && charging?.minutesLeft == nil && weak?.discharge == 10, "a weak charger leaves the rest to the battery")
        let plugged = StatsBreakdown(PowerDraw(load: 10, isPluggedIn: true), apps: 14), unplugged = StatsBreakdown(PowerDraw(load: 10), apps: 4)
        precondition(plugged.detail != unplugged.detail && plugged.items.count == 2 && unplugged.items.count == 3, "on the cable as soon as it is plugged in")
        precondition(plugged.items[1].value == MetricFormat.pending && unplugged.items[1].value == MetricFormat.watts(6), "the rest is not made up")
        precondition(browser?.parts?.map(\.memory).sorted() == [1000, 2000] && usages.first { $0.name == "other" }?.parts == nil, "one row per process, when several")
        let filter = [ProcessUsage(pid: 999_999, program: "/Applications/A.app/a"), .init(pid: 1, program: "/Library/SystemExtensions/A/a.systemextension/a")]
        precondition(AppUsage(id: "/Applications/A.app", name: "A", memory: 0, processes: filter).canQuit && !AppUsage(id: "/Applications/A.app#1", name: "A", memory: 0, processes: [filter[1]]).canQuit, "an app can be quit, not its extension")
        let part = browser?.parts?.first
        precondition(part?.isPart == true && part?.owner == browser?.id && browser?.isPart == false && browser?.isGroup == false, "a process answers for its app")
        precondition(AppUsage(id: "/a#1.app", name: "a", memory: 0, processes: [.init(pid: 1, program: "/a")]).isPart == false, "a # in a name is no process")
        let counts = NetworkCount.parse(Data(",bytes_in,bytes_out,\nMusic.66467,100,10,\na,b.c.7,5,6,\nbroken,1\n".utf8))
        precondition(counts == [66467: .init(received: 100, sent: 10), 7: .init(received: 5, sent: 6)], "nettop's lines")
        func signal(force: Bool, program: String? = nil) throws -> Int32? {
            let process = Process()
            process.executableURL = URL(filePath: "/bin/sleep")
            process.arguments = ["20"]
            try process.run()
            defer { process.terminate() }
            let pid = process.processIdentifier, usage = AppUsage(id: "sleep", name: "sleep", memory: 0, processes: [.init(pid: pid, program: program ?? ProcessOwner.executable(of: pid))])
            AppUsages().quit(usage, force: force)
            let end = Date.now + 1
            while process.isRunning, Date.now < end { usleep(10_000) }
            return process.isRunning ? nil : process.terminationStatus
        }
        let signals = try? [signal(force: false), signal(force: true), signal(force: true, program: "/usr/bin/other")]
        precondition(signals == [SIGTERM, SIGKILL, nil], "asked, forced, and never another program under the same number")
        func top(_ field: StatsRecord.Field, _ value: Double) -> Double { ActivityChart.scale([field], [value]).high }
        precondition(top(.cpu, 0.1) == 0.2 && top(.cpu, 0.4) == 0.5 && top(.cpu, 0.7) == 1 && top(.down, 0) == 10_000 && top(.down, 1_300_000) == 2_000_000, "a round figure at the top of the chart")
        func reading(_ received: Double?) -> ProcessReading { .init(pid: 1, time: 0, memory: 0, path: "a", network: received.map { .init(received: $0, sent: 0) }) }
        func down(_ from: Double?, _ to: Double?) -> Double? { AppUsage.usages(from: [reading(from)], to: [reading(to)], elapsed: 2, cores: 1) { $0.path }.first?.down }
        precondition(down(100, 300) == 100 && down(300, 100) == 0 && down(nil, 300) == 0 && down(100, nil) == nil, "a rate, never a negative one")
        precondition(ProcessOwner.extensionOwner(of: "/Library/SystemExtensions/A/com.a.app.vpn.systemextension/Contents/MacOS/vpn", among: [("com.a.ap", "/x"), ("com.a.app", "/Applications/A.app/")]) == "/Applications/A.app", "an extension counts with its app")
        precondition(AppUsages.sorted(usages, by: .cpu).first?.name == "Google Chrome"
                     && AppUsages.sorted(usages, by: .memory, matching: "OTH").map(\.name) == ["other"], "sorted and searched")
        precondition(AppUsages().state == .reading, "nothing read is not an empty list")
        func canQuit(_ id: String, _ program: String) -> Bool { AppUsage(id: id, name: id, memory: 0, processes: [.init(pid: 999_999, program: program)]).canQuit }
        precondition(!canQuit("cloudphotod", "/System/Library/PrivateFrameworks/a") && !canQuit("hidden", "") && canQuit("claude", "/Users/a/2.1.356")
                     && canQuit("/Applications/Safari.app", "/System/Library/Frameworks/WebKit.framework/a"), "a service is told by its program, not its name")
        let xcode = "/Applications/Xcode.app/Contents"
        precondition(ProcessOwner.bundlePath(of: "\(xcode)/MacOS/Xcode") != ProcessOwner.bundlePath(of: "\(xcode)/Developer/Applications/Simulator.app/Contents/MacOS/Simulator"), "an app inside another counts as itself")
        precondition(ProcessOwner.bundlePath(of: "/usr/bin/other") == nil && ProcessOwner.executable(of: getpid()) == Bundle.main.executablePath, "a command belongs to no app")
    }

    private static func music() {
        let lines = Lyrics.lines("[ar:Someone]\n[00:17.12] First\n[01:02.5][00:20.00]Twice\n[00:25.00]\nno time")
        precondition(lines.map(\.time) == [17.12, 20, 25, 62.5] && lines[1].text == "Twice" && lines[2].text.isEmpty, "LRC")
        precondition(Lyrics.index(at: 10, in: lines) == nil && Lyrics.index(at: 21, in: lines) == 1 && Lyrics.index(at: 500, in: lines) == 3, "line sung")
        precondition(Lyrics.parse(Data(#"{"instrumental":true,"plainLyrics":null,"syncedLyrics":null}"#.utf8)) == .instrumental, "instrumental")
        precondition(Lyrics.parse(Data(#"{"instrumental":false,"plainLyrics":"a\nb","syncedLyrics":null}"#.utf8)) == .plain("a\nb"), "untimed words")
        precondition(Lyrics.parse(Data("[]".utf8)) == nil, "garbage reads as nothing")
        let track = NowPlaying(app: .music, title: "A & B", artist: "C", album: "", duration: 9000, isPlaying: true, position: 0, date: .now)
        precondition(LyricsReader.request(track)?.url?.query() == "track_name=A%20%26%20B&artist_name=C", "only what the service accepts leaves")
        precondition(MusicQueue.parse(Data(#"[{"id":"1::2","title":"A","artist":"B","cover":null},{"id":"1::3","title":"C","artist":"","cover":"/9g="}]"#.utf8))
                     == [.init(id: "1::2", title: "A", artist: "B"), .init(id: "1::3", title: "C", artist: "", cover: Data([0xFF, 0xD8]))], "up next")
        let next = QueuedTrack(id: "2", title: "D", artist: "E"), known = QueuedTrack(id: "2", title: "D", artist: "E", cover: Data([1]))
        precondition(MusicQueue.following(track, in: [.init(id: "1", title: "A & B", artist: "C"), next], known: [known]) == [known]
                     && MusicQueue.following(track, in: [next], known: []) == [next], "the track playing does not follow itself, covers stay")
    }

    private static func batteries() {
        func device(_ id: String, _ level: Int, charging: Bool = false) -> DeviceBattery {
            DeviceBattery(id: id, name: id, symbol: "", levels: [.init(part: .main, value: level)], isCharging: charging)
        }
        var preferences = BatteryPreferences(devices: [.init(id: "b", original: "b", name: "Souris"), .init(id: "a", original: "a", isHidden: true)])
        precondition(preferences.arranged([device("a", 1), device("c", 2), device("b", 3)]).map(\.name) == ["Souris", "c"], "order, names, hidden, new last")
        precondition(preferences.completed(with: [device("a", 1)]) == nil && preferences.completed(with: [device("c", 1)])?.devices.count == 3, "new ones join")
        preferences.warnsWhenLow = true
        preferences.warnsWhenFull = true
        let phone = BatteryPreferences.Device(id: "00008150-001122334455667A", original: "iPhone"), mouse = BatteryPreferences.Device(id: "0A:1B:2C:3D:4E:5F", original: "Souris")
        precondition(phone.isMobile && phone.pace == 5 && !mouse.isMobile && mouse.pace == 15, "each kind has its usual pace")
        var tracker = BatteryAlertTracker()
        precondition(tracker.evaluate(device("b", 20), preferences) == .low(20) && tracker.evaluate(device("b", 19), preferences) == nil, "low, once")
        precondition(tracker.evaluate(device("b", 100, charging: true), preferences) == .full
                     && tracker.evaluate(device("b", 100, charging: true), preferences) == nil && tracker.evaluate(device("b", 10), preferences) == .low(10), "again after a charge")
        precondition(tracker.evaluate(device("c", 90), preferences) == nil && tracker.evaluate(device("c", 100), preferences) == .full, "a rise is a charge")
    }

    private static func calendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = Date(timeIntervalSinceReferenceDate: 86400 * 100 + 9 * 3600 + 30)
        func event(_ id: String, _ minutes: Double, isAllDay: Bool = false) -> CalendarEvent {
            CalendarEvent(id: id, title: id, start: now + minutes * 60, end: now + minutes * 60 + 1800, isAllDay: isAllDay, color: .black, location: "", callURL: nil)
        }
        precondition(CalendarEvent.countdown(to: now + 42, from: now, calendar: calendar) == "dans 42 s", "seconds in the last minute")
        func wake(_ starts: Double...) -> Double {
            CountdownSchedule.wake(after: now, events: starts.map { now + $0..<now + $0 + 1800 }).timeIntervalSince(now)
        }
        precondition(wake() == 30 && wake(500, 70) == 10 && wake(-60, 40) == 1 && wake(39.5) == 0.5, "the next minute, then each second")
        precondition(wake(310) == 10 && wake(-1) == 2 && wake(-1790) == 10, "five minutes before, after the start and at the end")
        func badge(_ seconds: Double) -> CalendarBadge { CalendarBadge([event("e", seconds / 60)], at: now) }
        precondition(badge(301) == .day && badge(300) == .event && badge(10) == .countdown(10) && badge(0.4) == .countdown(1), "red, then a countdown")
        precondition(badge(0) == .start && badge(-3) == .event && badge(-1799) == .event && badge(-1800) == .day, "red until the end only")
        let bar = CGRect(x: 100, y: 5, width: 394, height: 48), screen = CGRect(x: 0, y: 0, width: 2056, height: 1329)
        precondition(DockWidgetMetrics.drawerX(over: CGRect(x: 100, y: 5, width: 48, height: 48), bar: bar, screen: screen) == 100
                     && DockWidgetMetrics.drawerX(over: CGRect(x: 446, y: 5, width: 48, height: 48), bar: bar, screen: screen) == 214, "within the bar")
        precondition(LargeFile.parse(Data("/a b.dmg   kMDItemPhysicalSize = 5\n/c   kMDItemPhysicalSize = 9\n/d   kMDItemPhysicalSize = (null)\n".utf8))
                     == [LargeFile(path: "/c", size: 9), LargeFile(path: "/a b.dmg", size: 5)], "Spotlight's lines")
        precondition(CalendarEvent.urgency(of: now + 240, at: now) == .imminent && CalendarEvent.urgency(of: now + 3600, at: now) == .calm, "urgency")
        precondition(CalendarEvent.initials("Sara Adams") == "SA" && CalendarEvent.initials("jean.martin@example.com") == "JM", "initials")
        let days = CalendarBrief.days([event("tomorrow", 1440), event("b", 60), event("a", -10), event("all", 0, isAllDay: true)], from: now, calendar: calendar)
        precondition(days.map { $0.events.map(\.id) } == [["all", "a", "b"], ["tomorrow"]], "day by day, all day first")
        let events = [event("late", 3), event("asked", 30), event("other", 60), event("all", 60, isAllDay: true)]
        precondition(EventReminders.reminders(for: events, all: false, asked: ["asked", "late"], at: now).map(\.delay) == [1500], "five minutes before, never in the past")
        precondition(EventReminders.reminders(for: events, all: true, asked: [], at: now).count == 2, "every timed event")
        precondition(URL(string: "https://meet.google.com/abc").flatMap(VideoCall.name) == "Meet" && URL(string: "https://us02web.zoom.us/j/1").flatMap(VideoCall.name) == "Zoom", "service")

        let start = now + 600
        precondition(CalendarAgenda.opensCall(startingAt: start, lastJoined: nil, at: start) && !CalendarAgenda.opensCall(startingAt: start, lastJoined: now, at: start), "a call joined by hand is not opened again")
        precondition(!CalendarAgenda.opensCall(startingAt: start, lastJoined: nil, at: start + 90) && CalendarAgenda.opensCall(startingAt: start, lastJoined: now - 7200, at: start), "neither late nor held back by an old call")
        func call(_ id: String, _ minutes: Double, isAccepted: Bool = true) -> CalendarEvent {
            CalendarEvent(id: id, title: "Meet", start: now + minutes * 60, end: now + minutes * 60 + 1800, isAllDay: false, color: .black, location: "",
                          callURL: URL(string: "https://zoom.us/j/1"), isAccepted: isAccepted)
        }
        precondition(CalendarEvent.nextCall(in: [event("no call", 1), call("unanswered", 5, isAccepted: false), call("mine", 10)], at: now)?.id == "mine", "an unanswered invitation never opens")
        precondition(EventReminders.kept(["over", "hidden", "later"], [event("over", -60), event("later", 30)], at: now) == ["hidden", "later"], "a missing event keeps its reminder")
        precondition(EventReminders.reminders(for: [call("a", 30), call("b", 30), call("c", 40)], all: true, asked: [], at: now).map(\.event.id) == ["a", "c"], "one meeting in two calendars rings once")
        precondition(EventReminders.body(of: event("a", 30)).contains(CalendarEvent.time(now + 1800)), "the hour, not a delay")
        precondition(CalendarBrief.today([event("over", -120), event("next", 60), event("tomorrow", 1440), event("all", 0, isAllDay: true)], at: now, calendar: calendar).map(\.id) == ["over", "next"], "the whole day counts")
    }

    private static func permissions() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 944), card = CGSize(width: 330, height: 130)
        func place(_ settings: CGRect, from current: GuidePlacement.Side = .below) -> GuidePlacement {
            GuidePlacement(card: card, settings: settings, screen: screen, current: current)
        }
        precondition(place(CGRect(x: 100, y: 300, width: 715, height: 600)) == .init(origin: CGPoint(x: 400, y: 160), side: .below), "under the list")
        precondition(place(CGRect(x: 0, y: 0, width: 715, height: 940)).side == .right, "no room below: at the right")
        precondition(place(CGRect(x: 790, y: 0, width: 715, height: 940)).side == .left, "at the right of the screen: at the left")
        precondition(place(CGRect(x: 400, y: 0, width: 715, height: 600)).side == .left, "never above, whatever the room there")
        precondition(place(CGRect(x: 250, y: 0, width: 1000, height: 600)).side == .inside, "no room below nor aside: over its foot")
        precondition(place(CGRect(x: 400, y: 160, width: 715, height: 600), from: .left).side == .left, "it stays on its side while it fits")
        precondition(screen.contains(CGRect(origin: place(CGRect(x: 0, y: 0, width: 1512, height: 944)).origin, size: card)), "always on screen")
        precondition(PrivacySettings.notifications.url != nil && PrivacySettings.allFiles.url?.query() == "Privacy_AllFiles", "the right list")
    }

    private static func weather() {
        let hours = (0..<5).map { WeatherReport.Hour(date: Date(timeIntervalSince1970: Double($0) * 3600), temperature: 0, code: 0, isDay: true, rain: 0) }
        precondition(WeatherReport.hour(at: 0.5, in: hours) == hours[2] && WeatherReport.hour(at: 7, in: hours) == hours[4] && WeatherReport.hour(at: 0, in: []) == nil, "hour under the pointer")
        let record = StatsRecord(minute: 0, values: [0.5, .nan, 0, 0, 1200, 0, 0, 0, 0.25])
        precondition(StatsRecord.csv([record]) == "date,cpu,memory,pressure,disk,read,write,down,up,gpu\n1970-01-01T00:00:00Z,0.500,,0.000,0.000,1200,0,0,0,0.250\n", "CSV")
    }
}
#endif
