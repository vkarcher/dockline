import SwiftUI

/// Wakes at each minute, at each second of the last one before an event, and when the day's tile changes.
struct CountdownSchedule: TimelineSchedule {
    let events: [Range<Date>]

    func entries(from date: Date, mode: Mode) -> AnyIterator<Date> {
        var next: Date? = date
        return AnyIterator {
            defer { next = next.map { Self.wake(after: $0, events: events) } }
            return next
        }
    }

    static func wake(after date: Date, events: [Range<Date>]) -> Date {
        let minute = Date(timeIntervalSinceReferenceDate: ((date.timeIntervalSinceReferenceDate / 60).rounded(.down) + 1) * 60)
        let changes = events.flatMap { event in
            // Whole seconds before the start, wherever this one falls between two of them.
            let left = event.lowerBound.timeIntervalSince(date), second = left > 0 && left <= 60 ? event.lowerBound - (left.rounded(.up) - 1) : nil
            return [event.lowerBound - 300, event.lowerBound - 60, second, event.lowerBound, event.lowerBound + 3, event.upperBound]
        }
        return changes.compactMap(\.self).filter { $0 > date.addingTimeInterval(0.001) }.min().map { min($0, minute) } ?? minute
    }
}

/// The next event in full, with what can be done about it.
struct CalendarGlance: View {
    let agenda: CalendarAgenda

    var body: some View {
        Group {
            if agenda.permission != .granted {
                CalendarAccess(agenda: agenda)
            } else {
                TimelineView(.everyMinute) { context in
                    if let event = agenda.next(at: context.date) { next(event, at: context.date) } else {
                        NothingPlanned(agenda: agenda, free: "Aucun événement à venir")
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .onAppear(perform: agenda.refreshPermission)
        .task { await agenda.reminders.refreshPermission() }
    }

    private func next(_ event: CalendarEvent, at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: following(event, at: date) ?? " ").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 10) {
                Initials(text: CalendarEvent.initials(event.guests.first ?? event.title), color: Color(cgColor: event.color), size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: event.title).font(.system(size: 13, weight: .semibold))
                    Text(verbatim: event.hours).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                if let url = event.callURL {
                    Button("Rejoindre l’appel", systemImage: "video.fill") { agenda.join(url) }
                        .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 15)).help(Text("Rejoindre l’appel"))
                }
            }
            HStack(spacing: 6) {
                if !event.guests.isEmpty {
                    HStack(spacing: -5) {
                        ForEach(Array(event.guests.prefix(3).enumerated()), id: \.offset) { index, guest in
                            Initials(text: CalendarEvent.initials(guest), color: [.green, .teal, .pink][index], size: 17)
                        }
                    }
                    .accessibilityHidden(true)
                    Text(verbatim: "\(event.guests.count + 1)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                        .accessibilityLabel(Text("\(event.guests.count + 1) participants"))
                        .help(Text(verbatim: event.guests.joined(separator: ", ")))
                }
                Spacer(minLength: 0)
                pill("Suivant", isOn: false) { withAnimation(.smooth(duration: 0.25)) { agenda.skip(event) } }
                    .help(Text("Ignorer cet événement et montrer le suivant"))
                if event.start.timeIntervalSince(date) > EventReminders.lead {
                    let isAsked = agenda.reminders.asked.contains(event.id) || agenda.reminders.isOnForAll
                    pill(agenda.reminders.isDenied && isAsked ? "Notifications refusées" : isAsked ? "Rappel prévu" : "Rappel 5 min", isOn: isAsked) {
                        agenda.reminders.toggle(event)
                    }
                    .disabled(agenda.reminders.isOnForAll)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, DockWidgetMetrics.drawerPadding)
    }

    private func following(_ event: CalendarEvent, at date: Date) -> String? {
        let others = agenda.remaining.filter { $0.id != event.id && $0.start >= event.start }
        guard let next = CalendarEvent.next(in: others, at: date), Calendar.current.isDate(next.start, inSameDayAs: event.start) else { return nil }
        return String(localized: "puis \(CalendarEvent.time(next.start)) · \(next.title)")
    }

    private func pill(_ title: LocalizedStringResource, isOn: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 10.5, weight: .semibold)).fixedSize().padding(.horizontal, 10).frame(height: 22)
                .background(.primary.opacity(isOn ? 0.2 : 0.09), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

private struct Initials: View {
    let text: String
    let color: Color
    let size: CGFloat

    var body: some View {
        Text(verbatim: text).font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.white).minimumScaleFactor(0.6).lineLimit(1)
            .frame(width: size, height: size).background(color.mix(with: .black, by: 0.25), in: .circle).accessibilityHidden(true)
    }
}

struct NothingPlanned: View {
    let agenda: CalendarAgenda
    var symbol = "calendar"
    let free: LocalizedStringResource
    /// Where to pick what is read, when an empty agenda may come from there.
    var chooseCalendars: (() -> Void)?

    var body: some View {
        if agenda.hasSkippedUpcoming {
            DrawerNotice(symbol: "calendar", title: "Rien d’autre de prévu", detail: "Tu as ignoré les autres événements.") {
                Button("Réafficher les événements ignorés") { agenda.restoreSkipped() }
            }
        } else {
            DrawerNotice(symbol: symbol, title: free) {
                if let chooseCalendars { Button("Choisir les calendriers…", action: chooseCalendars) }
            }
        }
    }
}

/// What to say, and to press, until the calendar may be read.
struct CalendarAccess: View {
    let agenda: CalendarAgenda

    var body: some View {
        if agenda.permission == .denied {
            DrawerNotice(symbol: "calendar", title: "Calendrier non autorisé") {
                Button("Ouvrir Réglages Système…") { PrivacySettings.calendars.open() }
            }
        } else {
            DrawerNotice(symbol: "calendar", title: "Tes événements ici", detail: "\(HostApp.name) les lit sur ce Mac, sans rien envoyer.") {
                Button("Autoriser l’accès…") { Task { await agenda.requestPermission() } }
            }
        }
    }
}
