import CoreGraphics
import Foundation

public nonisolated struct CalendarEvent: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let start: Date
    public let end: Date
    public let isAllDay: Bool
    /// The calendar's colour.
    public let color: CGColor
    let location: String
    let callURL: URL?
    /// Calendar's own identifier, shared by every occurrence.
    var eventID = ""
    /// Everybody invited but the owner.
    var guests: [String] = []
    /// False for an invitation still waiting for an answer.
    var isAccepted = true

    /// The event worth announcing: one under way for less than ten minutes, else the next to start.
    static func next(in events: [CalendarEvent], at date: Date) -> CalendarEvent? {
        events.filter { !$0.isAllDay && $0.end > date && $0.start > date.addingTimeInterval(-600) }.min { $0.start < $1.start }
    }

    /// The call that may open by itself: never one from an invitation nobody answered, which anyone can send.
    static func nextCall(in events: [CalendarEvent], at date: Date) -> CalendarEvent? {
        events.filter { $0.callURL != nil && $0.isAccepted && !$0.isAllDay && $0.start > date }.min { $0.start < $1.start }
    }

    /// The same meeting in two calendars is one meeting.
    static func unique(_ events: [CalendarEvent]) -> [CalendarEvent] {
        var seen: Set<[String]> = []
        return events.filter { seen.insert([$0.title, "\($0.start.timeIntervalSince1970)"]).inserted }
    }

    /// « maintenant », « dans 12 min », « dans 2 h 05 », then the day and time.
    public static func countdown(to start: Date, from date: Date, calendar: Calendar = .current) -> String {
        let seconds = Int(start.timeIntervalSince(date).rounded(.up))
        if (1..<60).contains(seconds) { return String(localized: "dans \(seconds) s") }
        let minutes = Int((start.timeIntervalSince(date) / 60).rounded(.up))
        if minutes <= 0 { return String(localized: "maintenant") }
        if minutes < 60 { return String(localized: "dans \(minutes) min") }
        if minutes < 6 * 60 {
            let rest = minutes % 60
            return rest == 0 ? String(localized: "dans \(minutes / 60) h")
                             : String(localized: "dans \(minutes / 60) h \(String(format: "%02d", rest))")
        }
        let time = start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: MetricFormat.locale, calendar: calendar))
        if calendar.isDate(start, inSameDayAs: date) { return time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: date), calendar.isDate(start, inSameDayAs: tomorrow) {
            return String(localized: "demain, \(time)")
        }
        return "\(start.formatted(.dateTime.weekday(.wide).locale(MetricFormat.locale))), \(time)"
    }
}

nonisolated extension CalendarEvent {
    enum Urgency { case calm, soon, imminent }

    /// The countdown changes colour a quarter of an hour, then five minutes before.
    static func urgency(of start: Date, at date: Date) -> Urgency {
        let minutes = start.timeIntervalSince(date) / 60
        return minutes <= 5 ? .imminent : minutes <= 15 ? .soon : .calm
    }

    /// « SA » for Sara Adams.
    static func initials(_ name: String) -> String {
        // An invitation often carries only an address.
        let words = (name.split(separator: "@").first ?? "").split { " .-_".contains($0) }
        return words.compactMap(\.first).filter { $0.isLetter || $0.isNumber }.prefix(2).map { String($0).uppercased() }.joined()
    }
}

/// Finds the video call of an event, wherever its organiser pasted the link.
nonisolated enum VideoCall {
    private static let services = ["zoom.us", "zoom.com", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com",
                                   "whereby.com", "facetime.apple.com", "meet.jit.si", "app.slack.com", "discord.gg", "around.co"]

    static func link(in texts: [String?]) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap(\.self) where text.contains(".") {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let url = match.url, isCall(url) { return url }
            }
        }
        return nil
    }

    /// « Meet », beside the hours of the event.
    static func name(_ url: URL) -> String? {
        let names = ["zoom": "Zoom", "google": "Meet", "microsoft": "Teams", "live": "Teams", "webex": "Webex", "whereby": "Whereby",
                     "apple": "FaceTime", "jit": "Jitsi", "slack": "Slack", "discord": "Discord", "around": "Around"]
        return url.host()?.split(separator: ".").dropLast().last.flatMap { names[String($0)] }
    }

    /// Https only, and the host itself or a subdomain: `zoom.us.example.com` is not Zoom.
    static func isCall(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host()?.lowercased(), url.path().count > 1 else { return false }
        return services.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}
