import SwiftUI

nonisolated enum WeatherPage: String, DrawerPage {
    case now, hours, days

    var title: LocalizedStringResource {
        switch self {
        case .now: "Maintenant"
        case .hours: "Par heure"
        case .days: "7 jours"
        }
    }

    var symbol: String {
        switch self {
        case .now: "thermometer.medium"
        case .hours: "clock"
        case .days: "calendar"
        }
    }
}

struct WeatherDrawer: View {
    let weather: WeatherService
    @Bindable var options: DockWidgetOptions
    @State private var isSearching = false

    var body: some View {
        if weather.place == nil || isSearching {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Ta ville").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if weather.place != nil { Button("Annuler") { isSearching = false }.buttonStyle(.plain).foregroundStyle(.secondary) }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if weather.places.count > 1 { SavedPlaces(weather: weather) { isSearching = false } }
                        CitySearch(weather: weather) { isSearching = false }
                    }
                }
            }
            .padding(DockWidgetMetrics.drawerPadding)
            .frame(maxHeight: .infinity, alignment: .top)
        } else if let report = weather.report {
            VStack(spacing: 17) {
                DrawerTabs(selection: $options.weatherPage) {
                    DrawerTool(symbol: "location", title: "Changer de ville") { isSearching = true }
                    DrawerTool(symbol: "cloud.sun.fill", title: "Ouvrir Météo") {
                        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.weather") { NSWorkspace.shared.open(app) }
                    }
                }
                .padding(.horizontal, DockWidgetMetrics.drawerPadding)
                ZStack(alignment: .top) {
                    switch options.weatherPage {
                    case .now: WeatherNow(report: report, place: weather.place?.name ?? "").transition(.opacity)
                    case .hours: WeatherHours(report: report).transition(.opacity)
                    case .days: WeatherDays(report: report).transition(.opacity)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .padding(.top, DockWidgetMetrics.drawerPadding).padding(.bottom, MediaMetrics.bottomInset)
        } else if weather.isFailing {
            DrawerNotice(symbol: "wifi.slash", title: "Météo injoignable", detail: "Vérifie ta connexion. Nouvel essai dans quelques minutes.") {}
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Asked by Open-Meteo's licence (CC BY 4.0).
struct WeatherAttribution: View {
    var body: some View {
        if let url = URL(string: "https://open-meteo.com/") {
            Link(destination: url) { Text("Météo : Open-Meteo.com") }.font(.system(size: 8.5)).foregroundStyle(.tertiary)
        }
    }
}

/// The cities already chosen, one click away.
private struct SavedPlaces: View {
    let weather: WeatherService
    let close: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            ForEach(weather.places) { place in
                let isCurrent = place == weather.place
                HStack(spacing: 6) {
                    Button {
                        weather.choose(place)
                        close()
                    } label: {
                        HStack(spacing: 6) {
                            Text(verbatim: place.name).font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                            Text(verbatim: place.detail).font(.system(size: 10)).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        .lineLimit(1).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    if isCurrent {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).frame(width: 22)
                            .accessibilityHidden(true)
                    } else {
                        DrawerTool(symbol: "xmark", title: "Retirer \(place.name)") { weather.remove(place) }
                    }
                }
                .frame(height: 24)
            }
        }
    }
}
