import SwiftUI
import UniformTypeIdentifiers

/// Every choice about the widgets, to place in a form.
public struct DockWidgetsSections: View {
    let widgets: DockWidgets

    public init(widgets: DockWidgets) { self.widgets = widgets }

    public var body: some View {
        DockPlacementSection(widgets: widgets)
        Section("Mesures") { DockStatsOptions(widgets: widgets) }
        MeasureHistorySection(widgets: widgets)
        MeasureAlertsSection(widgets: widgets)
        Section("Calendrier") { DockCalendarOptions(agenda: widgets.agenda) }
        Section("Musique") { DockMusicOptions(widgets: widgets) }
        Section("Météo") { DockWeatherOptions(widgets: widgets) }
    }
}

/// One row per widget: shown, side, size, and its rank on its side.
private struct DockPlacementSection: View {
    @Bindable var widgets: DockWidgets

    var body: some View {
        Section {
            ForEach($widgets.placements.filter { widgets.isAvailable($0.wrappedValue.widget) }) { $placement in
                HStack(spacing: 8) {
                    Toggle(isOn: $placement.isShown) {
                        Label {
                            Text(placement.widget.title)
                            if widgets.leftOut.contains(placement.widget) {
                                Text("Pas assez de place").font(.callout).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: placement.widget.symbol).foregroundStyle(.secondary).frame(width: 22)
                        }
                    }
                    .toggleStyle(.checkbox)
                    Spacer(minLength: 8)
                    Group {
                        Picker("Taille", selection: $placement.form) { ForEach(DockWidgetForm.allCases) { Text($0.title).tag($0) } }
                        Picker("Côté", selection: $placement.side) { ForEach(DockSide.allCases) { Text($0.title).tag($0) } }
                    }
                    .labelsHidden().fixedSize()
                    ReorderButtons(items: $widgets.placements, id: placement.id)
                }
            }
        } header: {
            Text("Widgets")
        } footer: {
            Text("De haut en bas ici, de gauche à droite à côté du Dock. Un widget qui ne tient pas passe en compact, puis de l’autre côté. Clic droit sur un widget pour ses propres choix.")
        }
    }
}

struct DockStatsOptions: View {
    let widgets: DockWidgets

    var body: some View {
        @Bindable var options = widgets.options
        Picker("Mesure affichée", selection: $options.graphed) {
            ForEach(StatsRecord.Field.graphable, id: \.self) { Text($0.title).tag($0) }
        }
        Picker(selection: $options.secondGraphed) {
            Text("Aucune").tag(StatsRecord.Field?.none)
            ForEach(StatsRecord.Field.graphable, id: \.self) { Text($0.title).tag(StatsRecord.Field?.some($0)) }
        } label: {
            Text("Deuxième mesure")
            Text("Sur un Dock assez haut pour les graphiques.")
        }
        Picker("Durée du graphique", selection: $options.graphSeconds) {
            Text("30 s").tag(30)
            Text("1 min").tag(60)
        }
        Toggle("Afficher le nom de la mesure", isOn: $options.showsLabel)
    }
}

/// The measures kept minute by minute, and the way to take them elsewhere.
public struct MeasureHistorySection: View {
    let widgets: DockWidgets
    @State private var exportFailed = false

    public init(widgets: DockWidgets) { self.widgets = widgets }

    public var body: some View {
        Section("Historique") {
            LabeledContent {
                Menu("Exporter en CSV…") {
                    ForEach(StatsRange.allCases) { range in Button { export(range) } label: { Text(range.title) } }
                }
                .fixedSize()
            } label: {
                Text("30 jours, sur ce Mac")
                if exportFailed { Text("L’export n’a pas pu être écrit. Choisis un autre dossier.") }
            }
        }
    }

    private func export(_ range: StatsRange) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = String(localized: "Mesures \(Date.now.formatted(.iso8601.year().month().day())).csv")
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            let data = Data(StatsRecord.csv(await widgets.history.minutes(over: range)).utf8)
            do {
                try data.write(to: url, options: .atomic)
                exportFailed = false
            } catch { exportFailed = true }
        }
    }
}

/// When a measure stays too high.
public struct MeasureAlertsSection: View {
    let widgets: DockWidgets

    public init(widgets: DockWidgets) { self.widgets = widgets }

    public var body: some View {
        @Bindable var alerts = widgets.alerts
        Section("Me prévenir au-dessus de") {
            ForEach($alerts.rules) { $rule in
                LabeledContent {
                    Stepper(value: $rule.threshold, in: 0.5...0.95, step: 0.05) { Text(rule.subject.label) }.labelsHidden()
                    Toggle(isOn: $rule.isOn) { Text(rule.subject.label) }.labelsHidden().toggleStyle(.switch)
                } label: {
                    Text("\(String(localized: rule.subject.label)), \(MetricFormat.percent(rule.threshold))").monospacedDigit()
                    Text(rule.holdSeconds > 0 ? "Pendant \(Int(rule.holdSeconds)) s" : "Dès que le seuil est passé")
                }
            }
            LabeledContent("Notifications") {
                switch alerts.permission {
                case .granted: GrantedStatus()
                case .denied: Text("Refusées dans Réglages Système").foregroundStyle(.secondary)
                case .notAsked, .unknown: Button("Autoriser…") { Task { await alerts.requestPermission() } }
                }
            }
        }
        .task { await alerts.refreshPermission() }
    }
}

struct DockMusicOptions: View {
    let widgets: DockWidgets

    var body: some View {
        @Bindable var options = widgets.options
        @Bindable var music = widgets.music
        LabeledContent {
            switch widgets.music.permission {
            case .granted: GrantedStatus()
            case .denied: Button("Ouvrir Réglages Système…") { PrivacySettings.automation.open() }
            case .notAsked: Button("Autoriser l’accès…") { widgets.music.requestPermission() }
            case .notRunning: Text("Ouvre Musique ou Spotify").foregroundStyle(.secondary)
            }
        } label: {
            Text("Pochette et commandes")
            Text("Musique ou Spotify, celui qui joue.")
        }
        LabeledContent {
            if !music.readsLibrary {
                Button("Autoriser l’accès…") { music.readsLibrary = true }
            } else {
                switch music.library.state {
                case .loaded: GrantedStatus()
                case .unreadable: Button("Ouvrir Réglages Système…") { PrivacySettings.mediaLibrary.open() }
                case .idle, .loading: ProgressView().controlSize(.small)
                }
            }
        } label: {
            Text("Playlists, artistes et écoutes")
            Text("La bibliothèque de Musique, lue sur ce Mac seulement.")
        }
        // Only reading it tells whether macOS allows it.
        .task(id: music.readsLibrary && music.library.state == .idle) { if music.readsLibrary { await music.library.load() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if music.library.state == .unreadable { Task { await music.library.load() } }
        }
        .onDisappear { music.library.close() }
        Picker("Quand rien ne joue", selection: $options.idleMusic) { ForEach(IdleMusic.allCases) { Text($0.title).tag($0) } }
        Toggle(isOn: Binding(get: { options.firstLevel(of: .music) == .glance }, set: { options.setFirstLevel($0 ? .glance : .full, of: .music) })) {
            Text("Commencer par le lecteur et les paroles")
            Text("Sinon, le premier clic ouvre la file d’attente et les playlists.")
        }
        Toggle(isOn: $music.fetchesLyrics) {
            Text("Paroles")
            Text("LRCLIB reçoit le titre, l’artiste, l’album et la durée du morceau, seulement tiroir ouvert.")
        }
    }
}

struct DockWeatherOptions: View {
    let widgets: DockWidgets
    @State private var isChoosing = false

    var body: some View {
        LabeledContent {
            Button("Choisir une ville…") { isChoosing = true }
                .popover(isPresented: $isChoosing) { CitySearch(weather: widgets.weather) { isChoosing = false }.padding().frame(width: 300) }
        } label: {
            if let place = widgets.weather.place { Text(verbatim: place.name) } else { Text("Ville") }
            Text("Seule une position arrondie à 10 km part chez Open-Meteo.")
        }
    }
}

private extension StatsAlertRule.Subject {
    var label: LocalizedStringResource {
        switch self {
        case .cpu: "Processeur"
        case .memory: "Mémoire"
        case .disk: "Disque"
        }
    }
}

#Preview {
    Form { DockWidgetsSections(widgets: DockWidgets(monitor: Monitor(), historyFolder: .temporaryDirectory)) }
        .formStyle(.grouped).frame(width: 600, height: 800)
}
