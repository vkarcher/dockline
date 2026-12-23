import SwiftUI

/// Compact: the day, red around an event only. Full: the day, the next event and its countdown.
struct CalendarWidget: View {
    let agenda: CalendarAgenda
    let isCompact: Bool
    @Environment(\.dockScale) private var scale

    var body: some View {
        let events = agenda.remaining.filter { !$0.isAllDay }
        TimelineView(CountdownSchedule(events: events.map { $0.start..<max($0.start, $0.end) })) { context in
            let badge = CalendarBadge(events, at: context.date)
            if isCompact {
                let next = agenda.next(at: context.date)
                DayTile(date: context.date, badge: badge, radius: 0)
                    .help(Text(verbatim: next.map { "\($0.title), \(CalendarEvent.countdown(to: $0.start, from: context.date))" } ?? ""))
            } else {
                HStack(spacing: 10 * scale) {
                    DayTile(date: context.date, badge: badge, radius: 7 * scale).frame(width: 34 * scale, height: 34 * scale)
                    if agenda.permission != .granted {
                        notice("Calendrier non autorisé")
                    } else if let event = agenda.next(at: context.date) {
                        next(event, at: context.date)
                    } else {
                        notice(agenda.hasSkippedUpcoming ? "Rien d’autre de prévu" : "Rien de prévu")
                    }
                }
                .padding(.leading, 8 * scale).padding(.trailing, 12 * scale)
            }
        }
    }

    private func next(_ event: CalendarEvent, at date: Date) -> some View {
        HStack(spacing: 8 * scale) {
            VStack(alignment: .leading, spacing: 1 * scale) {
                Text(verbatim: event.title).dockFont(12, .semibold)
                HStack(spacing: 6 * scale) {
                    Text(event.start, format: Date.FormatStyle(date: .omitted, time: .shortened, locale: MetricFormat.locale))
                        .foregroundStyle(.secondary)
                    if event.start.timeIntervalSince(date) < 6 * 3600 {
                        Text(verbatim: CalendarEvent.countdown(to: event.start, from: date)).fontWeight(.medium).foregroundStyle(CalendarEvent.urgency(of: event.start, at: date).color)
                    }
                }
                .dockFont(10.5).monospacedDigit()
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let url = event.callURL {
                Button("Rejoindre l’appel", systemImage: "video.fill") { agenda.join(url) }
                    .labelStyle(.iconOnly).buttonStyle(.plain).dockFont(13).foregroundStyle(Color.eventAccent).help(Text("Rejoindre l’appel"))
            }
        }
    }

    private func notice(_ text: LocalizedStringResource) -> some View {
        Text(text).dockFont(12, .medium).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What the day's tile announces.
nonisolated enum CalendarBadge: Equatable {
    /// Nothing close: the day, on the widget's own plate.
    case day
    /// An event five minutes away or under way: the day, on red.
    case event
    case countdown(Int)
    case start

    /// Whole-day events are left out by the caller: they would keep the tile red all day.
    init(_ events: [CalendarEvent], at date: Date) {
        let seconds = events.map { $0.start.timeIntervalSince(date) }
        if let left = seconds.filter({ $0 > 0 }).min(), left <= 10 {
            self = .countdown(Int(left.rounded(.up)))
        } else if seconds.contains(where: { $0 > -3 && $0 <= 0 }) {
            self = .start
        } else {
            self = events.contains { $0.start.addingTimeInterval(-300) <= date && $0.end > date } ? .event : .day
        }
    }
}

struct DayTile: View {
    let date: Date
    let badge: CalendarBadge
    let radius: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height), isRed = badge != .day
            Group {
                switch badge {
                case .day, .event:
                    VStack(spacing: 0) {
                        Text(date, format: .dateTime.weekday(.abbreviated).locale(MetricFormat.locale))
                            .font(.system(size: side * 0.167, weight: .bold)).textCase(.uppercase)
                            .foregroundStyle(isRed ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                        Text(date, format: .dateTime.day()).font(.system(size: side * 0.36, weight: .bold)).monospacedDigit()
                    }
                case .countdown(let seconds):
                    Text(verbatim: "\(seconds)").font(.system(size: side * 0.52, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                case .start:
                    Text(verbatim: "GO").font(.system(size: side * 0.36, weight: .heavy, design: .rounded))
                }
            }
            .foregroundStyle(isRed ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background { if isRed { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.eventBadge.gradient) } }
            .animation(.smooth(duration: 0.3), value: badge)
        }
        .accessibilityElement(children: .combine)
    }
}

extension Color {
    static let eventAccent = Color(red: 0.96, green: 0.25, blue: 0.47)
    static let eventBadge = Color(red: 0.83, green: 0.17, blue: 0.34)
}

extension CalendarEvent.Urgency {
    var color: Color {
        switch self {
        case .calm: .secondary
        case .soon: .orange
        case .imminent: .eventAccent
        }
    }
}
