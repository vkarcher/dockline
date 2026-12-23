import SwiftUI

struct DockCalendarOptions: View {
    @Bindable var agenda: CalendarAgenda

    var body: some View {
        @Bindable var reminders = agenda.reminders
        Section("Calendrier") {
            LabeledContent("Accès au calendrier") {
                switch agenda.permission {
                case .granted: GrantedStatus()
                case .denied: Button("Ouvrir Réglages Système…") { PrivacySettings.calendars.open() }
                case .notAsked: Button("Autoriser l’accès…") { Task { await agenda.requestPermission() } }
                }
            }
            if agenda.permission == .granted {
                Toggle("Rappeler chaque événement 5 minutes avant", isOn: $reminders.isOnForAll)
                    .onChange(of: reminders.isOnForAll) { _, isOn in if isOn { reminders.requestThenSchedule() } }
                Toggle(isOn: $agenda.joinsCalls) {
                    Text("Ouvrir l’appel au début de l’événement")
                    Text("Seulement si le Mac est réveillé à cette heure.")
                }
                let sources = agenda.sources
                if !sources.isEmpty {
                    DisclosureGroup("Calendriers affichés") {
                        ForEach(sources) { source in
                            Toggle(isOn: Binding(get: { agenda.isShown(source.id) }, set: { agenda.setShown(source.id, $0) })) {
                                HStack(spacing: 6) {
                                    Circle().fill(Color(cgColor: source.color)).frame(width: 8, height: 8)
                                    Text(verbatim: source.title)
                                    Text(verbatim: source.account).foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
            }
        }
        .onAppear(perform: agenda.refreshPermission)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in agenda.refreshPermission() }
    }
}
