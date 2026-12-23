import SwiftUI

nonisolated enum StatsPage: String, DrawerPage {
    case overview, cpu, memory, storage, network

    var title: LocalizedStringResource {
        switch self {
        case .overview: "Aperçu"
        case .cpu: "CPU"
        case .memory: "Mémoire"
        case .storage: "Stockage"
        case .network: "Réseau"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.50percent"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .storage: "internaldrive"
        case .network: "network"
        }
    }

    /// What its history charts, the first one filled.
    var fields: [StatsRecord.Field] {
        switch self {
        case .overview: []
        case .cpu: [.cpu]
        case .memory: [.memory, .pressure]
        case .storage: [.read, .write]
        case .network: [.down, .up]
        }
    }

    /// The pages that list the apps.
    var order: AppUsages.Order? {
        switch self {
        case .cpu: .cpu
        case .memory: .memory
        case .overview, .storage, .network: nil
        }
    }
}

struct StatsDrawer: View {
    let widgets: DockWidgets
    @Environment(DockDrawerPresentation.self) private var presentation: DockDrawerPresentation?

    var body: some View {
        @Bindable var options = widgets.options
        let query = presentation?.query
        VStack(alignment: .leading, spacing: 0) {
            if let query {
                ProcessSearch(usages: widgets.usages, query: query) { presentation?.query = nil }
            } else {
                DrawerTabs(selection: $options.statsPage, onSearch: { presentation?.query = "" }) {
                    DrawerTool(symbol: "magnifyingglass", title: "Rechercher une app") { presentation?.query = "" }
                    DrawerTool(symbol: "waveform.path.ecg", title: "Ouvrir le Moniteur d’activité", action: Monitor.openActivityMonitor)
                }
                .padding(.horizontal, DockWidgetMetrics.drawerPadding)
                ZStack(alignment: .top) {
                    if options.statsPage == .overview {
                        ScrollView {
                            StatsOverview(monitor: widgets.monitor, seconds: options.graphSeconds) { page in
                                withAnimation(.smooth(duration: 0.25)) { options.statsPage = page }
                            }
                            .padding(.horizontal, DockWidgetMetrics.textInset)
                        }
                        .fadesAtEnds()
                        .transition(.opacity)
                    } else {
                        StatsDetail(widgets: widgets, page: options.statsPage).id(options.statsPage).transition(.opacity)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 8)
            }
        }
        .padding(.top, DockWidgetMetrics.drawerPadding)
        .frame(maxHeight: .infinity, alignment: .top)
        .task(id: query != nil || options.statsPage.order != nil) {
            if query != nil || options.statsPage.order != nil { await widgets.usages.watch() }
        }
    }
}
