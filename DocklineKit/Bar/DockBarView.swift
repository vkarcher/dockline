import SwiftUI

/// The widgets of one side. They stay drawn while nobody can see them, to be there at once: their sources stop, not they.
struct DockBarView: View {
    let widgets: DockWidgets
    let side: DockSide
    let open: (DockWidget) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let size = DockBarSize(height: proxy.size.height, fullWidth: widgets.barSize.fullWidth), placements = widgets.laidOut[side] ?? []
            HStack(spacing: DockWidgetMetrics.spacing) {
                ForEach(placements) { placement in
                    DockWidgetTile(widget: placement.widget, height: size.height) { open(placement.widget) } content: {
                        DockWidgetContent(widgets: widgets, placement: placement).environment(\.dockScale, size.scale(placement.form))
                    }
                    .frame(width: size.width(placement.form))
                    // The owner's choice: a tight Dock may show another size for now.
                    .contextMenu { DockWidgetMenu(widgets: widgets, placement: widgets.placements.first { $0.widget == placement.widget } ?? placement) }
                    .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0), value: placements)
            .frame(width: proxy.size.width, alignment: widgets.hugsTrailing(side) ? .trailing : .leading)
        }
        .padding(DockWidgetMetrics.barMargin)
    }
}

/// What a right click offers: the choices of Settings that concern one widget.
private struct DockWidgetMenu: View {
    let widgets: DockWidgets
    let placement: DockWidgetPlacement

    var body: some View {
        let widget = placement.widget
        Picker("Taille", selection: choice(placement.form) { $0.form = $1 }) { ForEach(DockWidgetForm.allCases) { Text($0.title).tag($0) } }
        Picker("Côté", selection: choice(placement.side) { $0.side = $1 }) { ForEach(DockSide.allCases) { Text($0.title).tag($0) } }
        if widget.levels.count > 1 {
            Toggle("Ouvrir en grand au premier clic", isOn: Binding(
                get: { widgets.options.firstLevel(of: widget) == .full },
                set: { widgets.options.setFirstLevel($0 ? .full : .glance, of: widget) }))
        }
        Divider()
        Button("Retirer du Dock") { widgets.update(widget) { $0.isShown = false } }
        Button("Réglages des widgets…", action: widgets.openSettings)
    }

    private func choice<Value>(_ value: Value, _ change: @escaping (inout DockWidgetPlacement, Value) -> Void) -> Binding<Value> {
        Binding(get: { value }, set: { new in
            var order = widgets.placements
            guard let index = order.firstIndex(where: { $0.widget == placement.widget }) else { return }
            change(&order[index], new)
            widgets.placements = widgets.settled(order, changing: placement.widget).order
        })
    }
}

struct DockWidgetContent: View {
    let widgets: DockWidgets
    let placement: DockWidgetPlacement

    var body: some View {
        let isCompact = placement.form == .compact
        switch placement.widget {
        case .weather: WeatherWidget(weather: widgets.weather, isCompact: isCompact)
        case .stats: StatsWidget(monitor: widgets.monitor, options: widgets.options, isCompact: isCompact)
        case .calendar: CalendarWidget(agenda: widgets.agenda, isCompact: isCompact)
        case .batteries: BatteriesWidget(batteries: widgets.batteries, options: widgets.options, isCompact: isCompact)
        case .music: MusicWidget(music: widgets.music, isCompact: isCompact)
        case .vpn, .appInstaller, .scenes, .atelier: widgets.hosted[placement.widget]?.tile(isCompact)
        }
    }
}

/// The plate a widget sits on, which opens its drawer.
struct DockWidgetTile<Content: View>: View {
    let widget: DockWidget
    let height: CGFloat
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        let radius = DockWidgetMetrics.radius(height: height)
        content
            .dockForeground()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
            .modifier(DockSurface(radius: radius))
            .contentShape(.rect)
            // Not a Button: the music widget holds buttons of its own.
            .onTapGesture(perform: action)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(widget.title))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }
}
