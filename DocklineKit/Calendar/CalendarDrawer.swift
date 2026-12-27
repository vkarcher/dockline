import SwiftUI

nonisolated enum CalendarPage: String, DrawerPage {
    case brief, month

    var title: LocalizedStringResource { self == .brief ? "Résumé" : "Mois" }
    var symbol: String { self == .brief ? "calendar.day.timeline.left" : "calendar" }
}

struct CalendarDrawer: View {
    let agenda: CalendarAgenda
    @Bindable var options: DockWidgetOptions
    let openSettings: () -> Void

    var body: some View {
        Group {
            if agenda.permission == .granted {
                VStack(alignment: .leading, spacing: 8) {
                    DrawerTabs(selection: $options.calendarPage) {
                        if !agenda.skipped.isEmpty {
                            DrawerTool(symbol: "arrow.uturn.backward", title: "Réafficher les événements ignorés") { agenda.restoreSkipped() }
                        }
                        DrawerTool(symbol: "arrow.up.forward.app", title: "Ouvrir Calendrier", action: agenda.openCalendar)
                    }
                    .padding(.horizontal, DockWidgetMetrics.drawerPadding)
                    ZStack(alignment: .top) {
                        switch options.calendarPage {
                        case .brief: CalendarBrief(agenda: agenda, openSettings: openSettings).transition(.opacity)
                        case .month: CalendarMonth(agenda: agenda).padding(.horizontal, DockWidgetMetrics.textInset).transition(.opacity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .padding(.top, DockWidgetMetrics.drawerPadding)
            } else {
                CalendarAccess(agenda: agenda)
            }
        }
        .onAppear(perform: agenda.refreshPermission)
    }
}

/// A month, and the events of the day picked in it.
private struct CalendarMonth: View {
    let agenda: CalendarAgenda
    @State private var month = Date.now
    @State private var day = Date.now
    @State private var events: [CalendarEvent] = []

    var body: some View {
        let grid = MonthGrid(containing: month)
        VStack(alignment: .leading, spacing: 8) {
            header
            MonthView(grid: grid, events: events, selection: $day)
            Divider()
            DayEvents(agenda: agenda, events: events.filter { $0.occurs(on: day) })
        }
        .task(id: Reading(month: grid.month, revision: agenda.revision)) {
            guard let first = grid.days.first, let last = grid.days.last,
                  let end = Calendar.current.date(byAdding: .day, value: 1, to: last) else { return }
            events = agenda.events(from: first, to: end)
        }
    }

    private struct Reading: Equatable {
        let month: Date
        let revision: Int
    }

    private var header: some View {
        HStack(spacing: 2) {
            Text(month, format: .dateTime.month(.wide).year().locale(MetricFormat.locale))
                .font(.system(size: 13, weight: .semibold)).textCase(nil)
            Spacer()
            move("chevron.left", "Mois précédent", by: -1)
            Button("Aujourd’hui") {
                month = .now
                day = .now
            }
            .font(.system(size: 11, weight: .medium)).buttonStyle(.plain).foregroundStyle(.secondary)
            move("chevron.right", "Mois suivant", by: 1)
        }
    }

    private func move(_ symbol: String, _ title: LocalizedStringResource, by months: Int) -> some View {
        Button {
            guard let next = Calendar.current.date(byAdding: .month, value: months, to: month) else { return }
            month = next
            day = Calendar.current.isDate(next, equalTo: .now, toGranularity: .month) ? .now : MonthGrid(containing: next).month
        } label: {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).frame(width: 22, height: 20).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }
}

/// The weeks, with a dot of the calendar's colour under each day that holds something.
private struct MonthView: View {
    let grid: MonthGrid
    let events: [CalendarEvent]
    @Binding var selection: Date

    var body: some View {
        let calendar = Calendar.current
        Grid(horizontalSpacing: 0, verticalSpacing: 1) {
            GridRow {
                ForEach(grid.days.prefix(7), id: \.self) { day in
                    Text(day, format: .dateTime.weekday(.narrow).locale(MetricFormat.locale))
                        .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.tertiary).frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(stride(from: 0, to: grid.days.count, by: 7)), id: \.self) { week in
                GridRow {
                    ForEach(grid.days[week..<week + 7], id: \.self) { day in
                        cell(day, isToday: calendar.isDateInToday(day), isSelected: calendar.isDate(day, inSameDayAs: selection),
                             isInMonth: calendar.isDate(day, equalTo: grid.month, toGranularity: .month))
                    }
                }
            }
        }
    }

    private func cell(_ day: Date, isToday: Bool, isSelected: Bool, isInMonth: Bool) -> some View {
        Button { selection = day } label: {
            VStack(spacing: 1) {
                Text(day, format: .dateTime.day()).font(.system(size: 11, weight: isToday ? .bold : .regular)).monospacedDigit()
                    .foregroundStyle(isToday && isSelected ? AnyShapeStyle(.white) : isToday ? AnyShapeStyle(Color.eventAccent)
                        : isInMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                Circle().fill(events.first { $0.occurs(on: day) }.map { Color(cgColor: $0.color) } ?? .clear).frame(width: 3.5, height: 3.5)
            }
            .frame(maxWidth: .infinity).frame(height: 23)
            .background {
                if isSelected { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isToday ? AnyShapeStyle(Color.eventAccent) : AnyShapeStyle(.quaternary)) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).day().month(.wide).locale(MetricFormat.locale)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct DayEvents: View {
    let agenda: CalendarAgenda
    let events: [CalendarEvent]

    var body: some View {
        if events.isEmpty {
            Text("Rien de prévu").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 6)
        } else {
            ScrollView {
                VStack(spacing: 4) { ForEach(events) { row($0) } }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func row(_ event: CalendarEvent) -> some View {
        HStack(spacing: 7) {
            Capsule().fill(Color(cgColor: event.color)).frame(width: 3, height: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: event.title).font(.system(size: 11.5, weight: .medium))
                Text(verbatim: event.hours).font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if let url = event.callURL, event.end > .now {
                Button("Rejoindre") { agenda.join(url) }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.small)
            }
        }
        .frame(height: 30)
    }
}

extension CalendarEvent {
    static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: MetricFormat.locale))
    }

    /// « 09:00 – 09:30 · Meet », or the place.
    var hours: String {
        if isAllDay { return String(localized: "toute la journée") }
        let hours = "\(Self.time(start)) – \(Self.time(end))"
        if let call = callURL.flatMap(VideoCall.name) { return "\(hours) · \(call)" }
        return location.isEmpty || location.contains("://") ? hours : "\(hours) · \(location)"
    }

    /// An event over several days shows on each; one that ends at midnight does not reach the next.
    public nonisolated func occurs(on day: Date, calendar: Calendar = .current) -> Bool {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return false }
        return self.start < end && (self.end > start || self.start >= start)
    }
}
