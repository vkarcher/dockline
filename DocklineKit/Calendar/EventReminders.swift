import Foundation
import Observation
import UserNotifications

/// Notifications five minutes before an event, handed to macOS in advance: nothing waits in the app.
@Observable
final class EventReminders {
    /// Before every event, or only those asked for one by one.
    var isOnForAll = UserDefaults.standard.bool(forKey: key) {
        didSet {
            UserDefaults.standard.set(isOnForAll, forKey: Self.key)
            schedule(events)
        }
    }
    private(set) var asked = Set(UserDefaults.standard.stringArray(forKey: askedKey) ?? []) {
        didSet { if asked != oldValue { UserDefaults.standard.set(asked.sorted(), forKey: Self.askedKey) } }
    }
    private(set) var isDenied = false
    /// The other alerts of the app share the same permission.
    @ObservationIgnored var onPermission: () -> Void = {}
    @ObservationIgnored private var events: [CalendarEvent] = []
    @ObservationIgnored private var scheduling: Task<Void, Never>?
    private static let key = "dockWidgets.calendar.reminders", askedKey = "dockWidgets.calendar.asked"
    private static let prefix = "event."
    nonisolated static let lead: TimeInterval = 300

    /// Only from the button of an event or the switch in Settings: macOS may ask for its permission here.
    func toggle(_ event: CalendarEvent) {
        if asked.remove(event.id) == nil { asked.insert(event.id) }
        requestThenSchedule()
    }

    func requestThenSchedule() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            onPermission()
            schedule(events)
        }
    }

    /// System Settings announces no change, so a view that shows a reminder asks when it opens.
    func refreshPermission() async {
        let wasDenied = isDenied
        await readPermission()
        // macOS dropped what was planned meanwhile.
        if wasDenied, !isDenied { schedule(events) }
    }

    private func readPermission() async {
        isDenied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// Replaces what was planned: an event moved or removed since must not ring at its old hour.
    func schedule(_ events: [CalendarEvent]) {
        self.events = events
        // What an earlier run of the app planned is still with macOS.
        let isUsed = isOnForAll || !asked.isEmpty
        // An event that is only missing may come back: its calendar was hidden, or it moved past the days read.
        asked = Self.kept(asked, events, at: .now)
        let previous = scheduling
        let wanted = Self.reminders(for: events, all: isOnForAll, asked: asked, at: .now)
        guard previous != nil || isUsed else { return }
        scheduling = Task {
            await previous?.value
            await readPermission()
            let center = UNUserNotificationCenter.current()
            let planned = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
            center.removePendingNotificationRequests(withIdentifiers: planned)
            for (event, delay) in wanted {
                let content = UNMutableNotificationContent()
                content.title = event.title
                content.body = Self.body(of: event)
                content.sound = .default
                try? await center.add(.init(identifier: Self.prefix + event.id, content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)))
            }
        }
    }

    func clear() { schedule([]) }

    /// The hour rather than « dans 5 minutes »: a Mac that slept shows the notification late.
    static func body(of event: CalendarEvent) -> String { String(localized: "Commence à \(CalendarEvent.time(event.start)).") }

    nonisolated static func kept(_ asked: Set<String>, _ events: [CalendarEvent], at date: Date) -> Set<String> {
        asked.subtracting(events.filter { $0.end <= date }.map(\.id))
    }

    /// The events to announce and the seconds to wait; macOS keeps 64 requests at most.
    nonisolated static func reminders(for events: [CalendarEvent], all: Bool, asked: Set<String>, at date: Date) -> [(event: CalendarEvent, delay: TimeInterval)] {
        CalendarEvent.unique(events.filter { !$0.isAllDay && (all || asked.contains($0.id)) })
            .map { ($0, $0.start.timeIntervalSince(date) - lead) }.filter { $0.1 > 0 }.sorted { $0.1 < $1.1 }.prefix(50).map { (event: $0.0, delay: $0.1) }
    }
}
