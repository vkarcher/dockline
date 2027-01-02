import SwiftUI

/// It fades in while `UnfoldingView` raises it; a second click unfolds it further, closing plays it backwards.
struct DockDrawerView: View {
    let widgets: DockWidgets
    let widget: DockWidget
    @Bindable var presentation: DockDrawerPresentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Critically damped, no bounce: 57 % of the way in 90 ms and at rest by 300 ms. From one level to
    /// the next, its height moves the same way (at rest by 250 ms) while the two contents cross.
    static let duration = 0.3
    private static let motion = Animation.spring(duration: duration, bounce: 0)
    private static let fade = Animation.easeInOut(duration: 0.2)
    /// How long the window outlives the closing: nothing is visible after that.
    static let closing: Duration = .milliseconds(320)

    var body: some View {
        let isOpen = presentation.isOpen
        VStack(spacing: DockWidgetMetrics.drawerGap) {
            if presentation.query != nil { DrawerSearchField(query: $presentation.query, prompt: widget == .music ? "Rechercher dans ta musique" : "Rechercher une app").transition(.opacity) }
            plate
        }
        .frame(width: DockWidgetMetrics.fullWidth)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { presentation.height = $0 }
        .animation(Self.fade, value: presentation.query != nil)
        .opacity(isOpen ? 1 : 0)
        .animation(Self.motion, value: isOpen)
        .padding(DockWidgetMetrics.drawerMargin)
        .padding(.bottom, DockDrawerController.sink)
        .frame(height: DockWidgetMetrics.drawerWindowHeight, alignment: .bottom)
        .dockForeground()
        .environment(presentation)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(widget.title))
    }

    /// Each level keeps its own height while they cross, so nothing reflows: only the plate grows, upward from its widget.
    private var plate: some View {
        let height = height(presentation.level)
        return ZStack(alignment: .top) {
            if presentation.level == .glance {
                glance.frame(height: self.height(.glance), alignment: .top).transition(.opacity)
            } else {
                full.frame(height: self.height(.full), alignment: .top).transition(.opacity)
            }
        }
        .animation(Self.fade, value: presentation.level)
        .frame(width: DockWidgetMetrics.fullWidth, height: height, alignment: .top)
        .modifier(PageArrows(presentation: presentation))
        .clipShape(.rect(cornerRadius: DockWidgetMetrics.drawerRadius, style: .continuous))
        .modifier(DockSurface(radius: DockWidgetMetrics.drawerRadius))
        .animation(reduceMotion ? nil : Self.motion, value: height)
    }

    /// Nil for the lists that set their own.
    private func height(_ level: DrawerLevel) -> CGFloat? {
        switch (widget, level) {
        case (.batteries, .glance), (.vpn, _), (.appInstaller, _), (.scenes, _), (.atelier, _): nil
        case (.stats, .glance): DockWidgetMetrics.statsGlanceHeight
        case (_, .glance): DockWidgetMetrics.glanceHeight
        case (.calendar, .full) where widgets.options.calendarPage == .month: DockWidgetMetrics.monthHeight
        case (_, .full): DockWidgetMetrics.drawerHeight
        }
    }

    @ViewBuilder private var glance: some View {
        switch widget {
        case .weather: WeatherGlance(weather: widgets.weather)
        case .stats: StatsGlance(monitor: widgets.monitor, options: widgets.options)
        case .calendar: CalendarGlance(agenda: widgets.agenda)
        case .batteries: BatteriesDrawer(batteries: widgets.batteries, options: widgets.options)
        case .music: MusicGlance(music: widgets.music)
        case .vpn, .appInstaller, .scenes, .atelier: widgets.hosted[widget]?.drawer()
        }
    }

    @ViewBuilder private var full: some View {
        switch widget {
        case .weather: WeatherDrawer(weather: widgets.weather, options: widgets.options)
        case .stats: StatsDrawer(widgets: widgets)
        case .calendar: CalendarDrawer(agenda: widgets.agenda, options: widgets.options, openSettings: widgets.openSettings)
        case .batteries: BatteriesDetail(widgets: widgets)
        case .vpn, .appInstaller, .scenes, .atelier: EmptyView()
        case .music: MusicDrawer(music: widgets.music, options: widgets.options)
        }
    }
}

/// An arrow at the side the pointer comes near, to the page before or after.
private struct PageArrows: ViewModifier {
    let presentation: DockDrawerPresentation
    @State private var side: Int?

    /// The margin only: beside it stand buttons, which an arrow would cover.
    private static let reach = DockWidgetMetrics.textInset, size: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .onContinuousHover { phase in
                // The tabs keep their line for themselves.
                guard case .active(let point) = phase, point.y > 40, presentation.level == .full, presentation.onKey != nil else { return side = nil }
                side = point.x < Self.reach ? -1 : point.x > DockWidgetMetrics.fullWidth - Self.reach ? 1 : nil
            }
            .overlay {
                GeometryReader { proxy in
                    if let side {
                        arrow(side).id(side).transition(.opacity)
                            .position(x: side < 0 ? Self.reach / 2 : proxy.size.width - Self.reach / 2, y: proxy.size.height * 0.58)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: side)
            }
    }

    /// The keyboard and VoiceOver have the tabs.
    private func arrow(_ side: Int) -> some View {
        Button { _ = presentation.onKey?(.page(side)) } label: {
            Image(systemName: side < 0 ? "chevron.left" : "chevron.right").font(.system(size: 9, weight: .bold))
                .frame(width: Self.size, height: Self.size).background(.regularMaterial, in: .circle)
                .overlay { Circle().strokeBorder(.primary.opacity(0.12), lineWidth: 0.5) }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
    }
}

/// Its own plate over the drawer, ready to type in.
private struct DrawerSearchField: View {
    @Binding var query: String?
    let prompt: LocalizedStringResource
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).accessibilityHidden(true)
            // Leaving, the field writes its text once more, which would open the search again.
            TextField("Rechercher", text: Binding(get: { query ?? "" }, set: { if query != nil { query = $0 } }), prompt: Text(prompt))
                .textFieldStyle(.plain).font(.system(size: 13)).focused($isFocused)
        }
        .padding(.horizontal, 12)
        .frame(height: DockWidgetMetrics.searchHeight)
        .modifier(DockSurface(radius: DockWidgetMetrics.searchHeight / 2))
        .onAppear { isFocused = true }
    }
}
