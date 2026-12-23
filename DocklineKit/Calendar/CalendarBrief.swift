import SwiftUI

/// The day in a sentence, then every event of the week to come, day by day.
struct CalendarBrief: View {
    let agenda: CalendarAgenda
    let openSettings: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date, events = agenda.remaining.filter { $0.end > now }
            if events.isEmpty {
                NothingPlanned(agenda: agenda, symbol: "checkmark.circle", free: "Rien de prévu", chooseCalendars: openSettings)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        summary(at: now)
                        ForEach(Self.days(events, from: now), id: \.day) { day, events in
                            if !Calendar.current.isDate(day, inSameDayAs: now) {
                                Text(day, format: .dateTime.weekday(.wide).day().month(.wide).locale(MetricFormat.locale))
                                    .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 4)
                            }
                            ForEach(events) { EventCard(event: $0, agenda: agenda, isNext: $0.id == agenda.next(at: now)?.id, now: now) }
                        }
                    }
                    .padding(.horizontal, DockWidgetMetrics.textInset).padding(.bottom, DockWidgetMetrics.drawerPadding)
                }
                .fadesAtEnds()
            }
        }
    }

    private func summary(at now: Date) -> some View {
        let today = Self.today(agenda.upcoming, at: now)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(today.isEmpty ? "Rien aujourd’hui" : "\(today.count) rendez-vous aujourd’hui")
                if let next = agenda.next(at: now) {
                    Text(verbatim: "·")
                    Text(verbatim: CalendarEvent.countdown(to: next.start, from: now)).foregroundStyle(CalendarEvent.urgency(of: next.start, at: now).color)
                }
            }
            .font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            if let end = today.map(\.end).max(), end > now {
                Text("Fini vers \(CalendarEvent.time(end))").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Those already over count too: the sentence is about the day.
    nonisolated static func today(_ events: [CalendarEvent], at now: Date, calendar: Calendar = .current) -> [CalendarEvent] {
        CalendarEvent.unique(events.filter { !$0.isAllDay && $0.occurs(on: now, calendar: calendar) })
    }

    /// Each day that still holds something; an event under way since yesterday belongs to today.
    nonisolated static func days(_ events: [CalendarEvent], from now: Date, calendar: Calendar = .current) -> [(day: Date, events: [CalendarEvent])] {
        Dictionary(grouping: events) { calendar.startOfDay(for: max($0.start, now)) }.sorted { $0.key < $1.key }
            .map { (day: $0.key, events: $0.value.sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }) }
    }
}

private struct EventCard: View {
    let event: CalendarEvent
    let agenda: CalendarAgenda
    let isNext: Bool
    let now: Date

    var body: some View {
        let color = Color(cgColor: event.color)
        // A call can be joined from a quarter of an hour before.
        let call = event.start.timeIntervalSince(now) < 900 ? event.callURL : nil
        HStack(spacing: 9) {
            Capsule().fill(color).frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: event.title).font(.system(size: 12, weight: .semibold))
                Text(verbatim: event.hours).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                if !event.guests.isEmpty {
                    Text("\(event.guests.count + 1) participants · \(event.guests.joined(separator: ", "))").font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            Button { if let call { agenda.join(call) } else { agenda.open(event) } } label: {
                Text(call == nil ? "Ouvrir" : "Rejoindre").font(.system(size: 11, weight: .semibold)).foregroundStyle(call == nil ? .primary : Color.white)
                    .padding(.horizontal, 11).frame(height: 23)
                    .background(call == nil ? AnyShapeStyle(.primary.opacity(0.12)) : AnyShapeStyle(Color.eventAccent), in: .capsule).contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .fixedSize(horizontal: false, vertical: true)
        .background(isNext ? AnyShapeStyle(color.opacity(0.18)) : AnyShapeStyle(.primary.opacity(0.06)), in: .rect(cornerRadius: 9, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.primary.opacity(0.06), lineWidth: 0.5) }
        .accessibilityElement(children: .contain)
    }
}
