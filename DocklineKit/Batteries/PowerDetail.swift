import SwiftUI

nonisolated enum BatteriesPage: String, DrawerPage {
    case power, devices

    var title: LocalizedStringResource { self == .power ? "Consommation" : "Batteries" }
    var symbol: String { self == .power ? "bolt" : "battery.75percent" }
}

/// The batteries in full: what the Mac draws and what for, then every device.
struct BatteriesDetail: View {
    let widgets: DockWidgets

    var body: some View {
        @Bindable var options = widgets.options
        VStack(alignment: .leading, spacing: 0) {
            DrawerTabs(selection: $options.batteriesPage) {
                if let open = widgets.openActivity { DrawerTool(symbol: "waveform.path.ecg", title: "Ouvrir le moniteur", action: open) }
            }
            .padding(.horizontal, DockWidgetMetrics.drawerPadding)
            ZStack(alignment: .top) {
                if options.batteriesPage == .power {
                    PowerDetail(usages: widgets.usages).transition(.opacity)
                } else {
                    ScrollView { BatteriesDrawer(batteries: widgets.batteries, options: options) }.fadesAtEnds().transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, 8)
        }
        .padding(.top, DockWidgetMetrics.drawerPadding)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Laid out as a page of the figures: the total, what it is made of, then the apps behind it.
private struct PowerDetail: View {
    let usages: AppUsages
    @State private var draw: PowerDraw?

    var body: some View {
        let text = StatsBreakdown(draw, apps: usages.state == .ready ? usages.all.reduce(0) { $0 + ($1.power ?? 0) } : nil)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                BreakdownHeadline(text: text)
                BreakdownBar(shares: text.shares)
                BreakdownFigures(items: text.items, columns: 3).help("macOS mesure le total une fois par minute. « Système » compte aussi l’écran et le réseau.")
                ProcessRows(usages: usages, order: .power, limit: 10).padding(.top, 4)
            }
            .padding(.horizontal, DockWidgetMetrics.textInset)
            .padding(.bottom, DockWidgetMetrics.drawerPadding)
        }
        .fadesAtEnds()
        .task { await usages.watch() }
        .task {
            #if DEBUG
            if let sample = PowerDraw.sample { return draw = sample }
            #endif
            while !Task.isCancelled {
                draw = PowerDraw.read()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

extension StatsBreakdown {
    /// `apps` is nil until they have been read twice.
    init(_ draw: PowerDraw?, apps: Double?) {
        let pending = MetricFormat.pending, color = (apps: Color.cyan, system: Color.orange, charge: Color.green)
        // The apps are read now, the Mac once a minute: during a burst they pass its figure, and the rest is unknown.
        let rest = draw.flatMap { draw in apps.map { draw.load - $0 } }.flatMap { $0 > 0 ? $0 : nil }, total = max(draw?.total ?? 0, 0.1)
        figure = draw.map { MetricFormat.watts($0.total) } ?? pending
        detail = switch draw {
        case nil: ""
        case let draw? where !draw.isPluggedIn: String(localized: "sur la batterie")
        case let draw? where draw.cable > 0 && draw.discharge >= 0.5: String(localized: "câble et batterie")
        default: String(localized: "sur le câble")
        }
        trailing = draw?.charger.map { String(localized: "\(MetricFormat.watts($0)) max") } ?? ""
        let time = draw?.minutesLeft.map { $0 < 60 ? "\($0) min" : "\($0 / 60) h \(String(format: "%02d", $0 % 60))" }
        if let draw, draw.charge >= 0.05 { shares.append((1, color.charge)) }
        shares.append(((draw?.load ?? 0) / total, color.system))
        shares.append((min(apps ?? 0, draw?.load ?? 0) / total, color.apps))
        items = [Item(color: color.apps, title: "Apps", value: apps.map(MetricFormat.watts) ?? pending),
                 Item(color: color.system, title: "Système", value: rest.map(MetricFormat.watts) ?? pending)]
        if let draw, draw.charge >= 0.05 {
            items.append(Item(color: color.charge, title: "Recharge", value: MetricFormat.watts(draw.charge), detail: time.map { String(localized: "en \($0)") }))
        } else if draw?.isPluggedIn == false {
            items.append(Item(color: .secondary, symbol: "clock", title: "Autonomie", value: time ?? pending))
        }
    }
}

#Preview { BatteriesDetail(widgets: DockWidgets(monitor: Monitor(), historyFolder: .temporaryDirectory)).frame(width: DockWidgetMetrics.fullWidth, height: DockWidgetMetrics.drawerHeight) }
