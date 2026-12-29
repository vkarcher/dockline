import AppKit
import EventKit
import Observation

/// The owner's events, read again only when a calendar changes, the day turns or the drawer shows another month.
@Observable
public final class CalendarAgenda {
    public enum Permission { case notAsked, denied, granted }

    public private(set) var permission = CalendarAgenda.currentPermission
    /// Today and the seven days after it.
    private(set) var upcoming: [CalendarEvent] = []
    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var pendingReload: Task<Void, Never>?
    /// The events passed over with « Suivant », until the app quits.
    private(set) var skipped: Set<String> = [] { didSet { scheduleJoin() } }
    let reminders = EventReminders()
    var hiddenCalendars: Set<String>? = (UserDefaults.standard.array(forKey: hiddenKey) as? [String]).map(Set.init) {
        didSet {
            UserDefaults.standard.set(hiddenCalendars?.sorted(), forKey: Self.hiddenKey)
            if isStarted, permission == .granted { reload() }
        }
    }
    /// Opens the video call of an event when it starts.
    var joinsCalls = UserDefaults.standard.bool(forKey: joinsKey) {
        didSet {
            UserDefaults.standard.set(joinsCalls, forKey: Self.joinsKey)
            scheduleJoin()
        }
    }
    @ObservationIgnored private var pendingJoin: Task<Void, Never>?
    @ObservationIgnored private var joined: [URL: Date] = [:]
    private static let hiddenKey = "dockWidgets.calendar.hidden", joinsKey = "dockWidgets.calendar.joins"
    /// Bumped at each change, so an open drawer reads its month again.
    public private(set) var revision = 0

    #if DEBUG
    func show(_ events: [CalendarEvent]) {
        upcoming = events
        permission = .granted
        isSample = true
    }
    @ObservationIgnored private var isSample = false
    #endif

    func start() {
        guard !isStarted else { return }
        isStarted = true
        permission = Self.currentPermission
        guard permission == .granted else { return }
        let store = EKEventStore()
        self.store = store
        for (name, object) in [(Notification.Name.EKEventStoreChanged, store as AnyObject?), (.NSCalendarDayChanged, nil), (.NSSystemClockDidChange, nil),
                               (.NSSystemTimeZoneDidChange, nil)] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleReload() }
            })
        }
        reload()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        pendingReload?.cancel()
        pendingReload = nil
        store = nil
        upcoming = []
        scheduleJoin()
        reminders.clear()
    }

    /// Only from the « Autoriser » button.
    public func requestPermission() async {
        _ = try? await EKEventStore().requestFullAccessToEvents()
        refreshPermission()
    }

    /// Read again when a view that shows it opens: System Settings announces no change.
    public func refreshPermission() {
        #if DEBUG
        if isSample { return }
        #endif
        let current = Self.currentPermission
        guard current != permission else { return }
        permission = current
        guard isStarted else { return }
        stop()
        start()
    }

    /// A sync posts dozens of changes in a row: they make one read.
    private func scheduleReload() {
        pendingReload?.cancel()
        pendingReload = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            self?.reload()
        }
    }

    private func reload() {
        let start = Calendar.current.startOfDay(for: .now)
        guard let end = Calendar.current.date(byAdding: .day, value: 8, to: start) else { return }
        upcoming = events(from: start, to: end)
        #if DEBUG
        // `-sample-event 320` on the command line: an event of twenty seconds, that many seconds after the launch, in no calendar.
        let delay = UserDefaults.standard.double(forKey: "sample-event")
        if delay > 0 {
            let start = NSRunningApplication.current.launchDate.map { $0 + delay } ?? .now
            upcoming.append(CalendarEvent(id: "sample", title: "Point d’équipe", start: start, end: start + 20, isAllDay: false,
                                          color: .init(red: 0.9, green: 0.2, blue: 0.4, alpha: 1), location: "", callURL: URL(string: "https://meet.google.com/abc"),
                                          guests: ["Sara Adams", "Peter Chen"]))
        }
        #endif
        revision += 1
        scheduleJoin()
        reminders.schedule(upcoming)
    }

    // MARK: - Next event

    /// The one to announce, those passed over left out.
    public func next(at date: Date) -> CalendarEvent? { CalendarEvent.next(in: remaining, at: date) }
    public var remaining: [CalendarEvent] { skipped.isEmpty ? upcoming : upcoming.filter { !skipped.contains($0.id) } }

    /// Nothing left to announce is not an empty agenda when the owner passed over the rest.
    var hasSkippedUpcoming: Bool { upcoming.contains { skipped.contains($0.id) && $0.end > .now } }

    func skip(_ event: CalendarEvent) { skipped.insert(event.id) }
    func restoreSkipped() { skipped = [] }

    func open(_ event: CalendarEvent) {
        if !event.eventID.isEmpty, let id = event.eventID.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
           let url = URL(string: "ical://ekevent/\(id)?method=show&options=more"), NSWorkspace.shared.open(url) { return }
        openCalendar()
    }

    public func openCalendar() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.open(app) }
    }

    /// Every button goes through here, so a call joined by hand is not opened again at its start.
    func join(_ url: URL) {
        joined[url] = .now
        NSWorkspace.shared.open(url)
    }

    /// A Mac that slept through the start does not open a call under way; one joined in the last half hour stays as it is.
    nonisolated static func opensCall(startingAt start: Date, lastJoined: Date?, at date: Date) -> Bool {
        (-1..<60).contains(date.timeIntervalSince(start)) && lastJoined.map { date.timeIntervalSince($0) > 1800 } ?? true
    }

    /// One wait, for the next call only; none at all while the option is off.
    private func scheduleJoin() {
        pendingJoin?.cancel()
        pendingJoin = nil
        guard joinsCalls, isStarted, let event = CalendarEvent.nextCall(in: remaining, at: .now), let url = event.callURL else { return }
        pendingJoin = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(event.start.timeIntervalSinceNow), tolerance: .seconds(1), clock: .continuous) } catch { return }
            guard let self else { return }
            if Self.opensCall(startingAt: event.start, lastJoined: joined[url], at: .now) { join(url) }
            // Past the start, so this one is not found again.
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            scheduleJoin()
        }
    }

    // MARK: - Calendars

    struct Source: Identifiable {
        let id: String
        let title: String
        let account: String
        let color: CGColor
    }

    var sources: [Source] {
        // The store itself is not observed.
        _ = revision
        return (store?.calendars(for: .event) ?? []).map {
            Source(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "", color: $0.cgColor ?? CGColor(gray: 0.5, alpha: 1))
        }
        .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    func isShown(_ calendar: String) -> Bool { !hidden.contains(calendar) }

    func setShown(_ calendar: String, _ shown: Bool) {
        hiddenCalendars = shown ? hidden.subtracting([calendar]) : hidden.union([calendar])
    }

    /// Birthdays stay out until the owner chooses.
    private var hidden: Set<String> {
        hiddenCalendars ?? Set((store?.calendars(for: .event) ?? []).filter { $0.type == .birthday }.map(\.calendarIdentifier))
    }

    /// shortcut: read on the main thread, a few milliseconds for a month; move it off if a very full calendar stutters.
    public func events(from start: Date, to end: Date) -> [CalendarEvent] {
        // Without a store there is only what was already read.
        guard let store else { return upcoming.filter { $0.start < end && $0.end > start } }
        let hidden = hidden, calendars = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        // An empty list would mean every calendar to EventKit.
        guard !calendars.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: calendars)).compactMap { event in
            let answer = event.attendees?.first(where: \.isCurrentUser)?.participantStatus
            guard let start = event.startDate, let end = event.endDate, event.status != .canceled, answer != .declined else { return nil }
            // The day an occurrence was planned for, not its hour: an event moved keeps its reminder.
            let occurrence = event.hasRecurrenceRules || event.isDetached ? "\((event.occurrenceDate ?? start).timeIntervalSince1970)" : ""
            return CalendarEvent(id: "\(event.eventIdentifier ?? UUID().uuidString)\(occurrence)",
                                 title: event.title ?? String(localized: "Sans titre"), start: start, end: end, isAllDay: event.isAllDay,
                                 color: event.calendar?.cgColor ?? CGColor(gray: 0.5, alpha: 1), location: event.location ?? "",
                                 callURL: VideoCall.link(in: [event.url?.absoluteString, event.location, event.notes]),
                                 eventID: event.eventIdentifier ?? "",
                                 guests: (event.attendees ?? []).filter { !$0.isCurrentUser && $0.participantType != .room }
                                     .map { $0.name ?? $0.url.absoluteString.replacing("mailto:", with: "") },
                                 isAccepted: answer == nil || answer == .accepted)
        }
        .sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }
    }

    private static var currentPermission: Permission {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }
}

/// The weeks a month view shows, Monday first where the region says so.
public nonisolated struct MonthGrid {
    public let days: [Date]
    public let month: Date

    public init(containing date: Date, calendar: Calendar = .current) {
        let first = calendar.dateInterval(of: .month, for: date)?.start ?? date
        month = first
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        let total = (offset + count + 6) / 7 * 7
        days = (0..<total).compactMap { calendar.date(byAdding: .day, value: $0 - offset, to: first) }
    }
}
