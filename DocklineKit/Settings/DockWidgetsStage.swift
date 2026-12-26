import AppKit
import SwiftUI

/// The Dock and its widgets at their real proportions, drawn over the host's own backdrop: a click picks a widget, a drag moves it.
public struct DockWidgetsStage<Backdrop: View>: View {
    private let widgets: DockWidgets
    @Binding private var selection: DockWidget
    private let backdrop: Backdrop
    @State private var drag: StageDrag?
    @State private var hovered: DockWidget?
    /// Falls back by itself when macOS takes the drag away, which ends no gesture.
    @GestureState private var isHeld = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var height: CGFloat { 158 }
    /// Leaves room for the names.
    private static var bottom: CGFloat { height - 40 }
    private static var space: NamedCoordinateSpace { .named("stage") }

    public init(widgets: DockWidgets, selection: Binding<DockWidget>, @ViewBuilder backdrop: () -> Backdrop) {
        self.widgets = widgets
        _selection = selection
        self.backdrop = backdrop()
    }

    public var body: some View {
        GeometryReader { proxy in
            // While one is dragged, the others already stand where a drop would leave them.
            let placements = (drag?.placements ?? widgets.placements).filter { widgets.isAvailable($0.widget) }
            let layout = StageLayout(width: proxy.size.width, bottom: Self.bottom, placements: placements)
            ZStack(alignment: .topLeading) {
                dock(layout)
                if let drag, let slot = layout.frames[drag.widget] { landing(slot, layout).transition(.opacity) }
                ForEach(DockSide.allCases.flatMap { side in widgets.offered.filter { $0.side == side } }) { tile($0, layout, width: proxy.size.width) }
                ring(layout).zIndex(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .coordinateSpace(Self.space)
            .animation(motion(.easeOut(duration: 0.15)), value: drag == nil)
        }
        .frame(height: Self.height)
        .onChange(of: isHeld) { if !isHeld { drag = nil } }
        .background { Color.clear.overlay { backdrop }.clipped() }
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
        .sensoryFeedback(trigger: drag?.placements) { $0 != nil && $1 != nil ? .alignment : nil }
    }

    private func motion(_ animation: Animation) -> Animation? { reduceMotion ? nil : animation }

    /// The host learns of a dragged widget at the drop: its settings would hold the pointer back.
    private var chosen: DockWidget { drag?.widget ?? selection }

    /// The others make way, the dropped one settles.
    private var settling: Animation? { motion(.spring(duration: 0.38, bounce: 0.22)) }

    /// Under the pointer while it is dragged, else at its place.
    private func frame(of widget: DockWidget, _ layout: StageLayout) -> CGRect {
        guard let drag, drag.widget == widget else { return layout.frames[widget] ?? .zero }
        return drag.origin.offsetBy(dx: drag.translation.width, dy: drag.translation.height)
    }

    /// It rises like an icon of the Dock, and a little more once taken.
    private func scale(of widget: DockWidget) -> CGFloat {
        if let drag { return drag.widget == widget ? 1.1 : 1 }
        return hovered == widget ? 1.06 : 1
    }

    private func tile(_ placement: DockWidgetPlacement, _ layout: StageLayout, width: CGFloat) -> some View {
        let widget = placement.widget, isChosen = widget == chosen, isDragged = drag?.widget == widget, frame = frame(of: widget, layout)
        let radius = DockWidgetMetrics.radius(height: layout.size.height)
        return Button { selection = widget } label: {
            VStack(spacing: 9) {
                DockWidgetContent(widgets: widgets, placement: placement)
                    .environment(\.dockScale, layout.size.scale(placement.form))
                    .allowsHitTesting(false)
                    .dockForeground()
                    .frame(width: frame.width, height: frame.height)
                    .clipShape(.rect(cornerRadius: radius, style: .continuous))
                    .modifier(DockSurface(radius: radius))
                    .saturation(placement.isShown ? 1 : 0).opacity(placement.isShown ? 1 : 0.45)
                    .shadow(color: .black.opacity(isDragged ? 0.4 : 0), radius: 14, y: 8)
                    .scaleEffect(scale(of: widget), anchor: .bottom)
                Text(widget.title).font(.system(size: 11, weight: isChosen ? .bold : .medium)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 3).lineLimit(1).minimumScaleFactor(0.65)
                    .frame(width: frame.width + 8, height: 14).padding(.horizontal, -4)
                    .opacity(isDragged ? 0 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(StageButtonStyle())
        .animation(motion(.spring(duration: 0.28, bounce: 0.3)), value: scale(of: widget))
        .animation(motion(.easeInOut(duration: 0.25)), value: placement.isShown)
        .onHover { isInside in if isInside { hovered = widget } else if hovered == widget { hovered = nil } }
        .pointerStyle(isDragged ? .grabActive : .grabIdle)
        .simultaneousGesture(moving(widget, layout, width: width))
        .contextMenu {
            Button("Vers la gauche") { step(placement, -1) }
            Button("Vers la droite") { step(placement, 1) }
        }
        .accessibilityLabel(Text(widget.title)).accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityAction(named: Text("Vers la gauche")) { step(placement, -1) }
        .accessibilityAction(named: Text("Vers la droite")) { step(placement, 1) }
        .offset(x: frame.minX, y: frame.minY)
        .animation(isDragged ? nil : settling, value: frame)
        .zIndex(isChosen ? 1 : 0)
    }

    /// One outline for all: it slides from a widget to the next and takes its size.
    private func ring(_ layout: StageLayout) -> some View {
        let frame = frame(of: chosen, layout), gap: CGFloat = 4
        return RoundedRectangle(cornerRadius: DockWidgetMetrics.radius(height: layout.size.height) + gap, style: .continuous)
            .strokeBorder(.tint, lineWidth: 2.5)
            .frame(width: frame.width + 2 * gap, height: frame.height + 2 * gap)
            .scaleEffect(scale(of: chosen), anchor: .bottom)
            .animation(motion(.spring(duration: 0.28, bounce: 0.3)), value: scale(of: chosen))
            .offset(x: frame.minX - gap, y: frame.minY - gap)
            .animation(drag == nil ? settling : nil, value: frame)
            .opacity(layout.frames[chosen] == nil ? 0 : 1)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    /// Where the widget goes if it is let go now.
    private func landing(_ slot: CGRect, _ layout: StageLayout) -> some View {
        let shape = RoundedRectangle(cornerRadius: DockWidgetMetrics.radius(height: layout.size.height), style: .continuous)
        return shape.fill(.white.opacity(0.18))
            .overlay { shape.strokeBorder(.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) }
            .frame(width: slot.width, height: slot.height)
            .offset(x: slot.minX, y: slot.minY)
            .animation(settling, value: slot)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func dock(_ layout: StageLayout) -> some View {
        let side = layout.size.height
        return HStack(spacing: side * 0.1) {
            ForEach(["com.apple.finder", "com.apple.mail", "com.apple.systempreferences"], id: \.self) { id in
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: side * 0.77, height: side * 0.77)
                }
            }
        }
        .frame(width: layout.dock.width, height: side)
        .modifier(DockSurface(radius: DockWidgetMetrics.radius(height: side)))
        .offset(x: layout.dock.minX, y: layout.dock.minY)
        .animation(settling, value: layout.dock)
        .accessibilityHidden(true)
    }

    // MARK: - Moving

    private func moving(_ widget: DockWidget, _ layout: StageLayout, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: Self.space)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged { value in
                guard let origin = drag?.origin ?? layout.frames[widget] else { return }
                // Taken out of the picture, it goes back where it was.
                let isInside = CGRect(x: 0, y: 0, width: width, height: Self.height).insetBy(dx: -12, dy: -12).contains(value.location)
                let order = isInside ? StageLayout.nearest(widget, to: origin.midX + value.translation.width, width: width, placements: widgets.placements, offered: widgets.offered)
                    : widgets.placements
                drag = StageDrag(widget: widget, origin: origin, translation: value.translation, placements: order)
            }
            .onEnded { _ in
                withAnimation(settling) {
                    if let order = drag?.placements, order != widgets.placements { widgets.placements = order }
                    drag = nil
                    selection = widget
                }
            }
    }

    /// Past the end of its side, a widget goes to the other one.
    private func step(_ placement: DockWidgetPlacement, _ offset: Int) {
        let side = widgets.offered.filter { $0.side == placement.side }
        guard let index = side.firstIndex(of: placement) else { return }
        if side.indices.contains(index + offset) {
            move(placement.widget, to: placement.side, at: index + offset)
        } else if (offset > 0) == (placement.side == .left) {
            move(placement.widget, to: placement.side.other, at: offset > 0 ? 0 : .max)
        }
    }

    private func move(_ widget: DockWidget, to side: DockSide, at index: Int) {
        selection = widget
        widgets.placements = widgets.placements.moving(widget, to: side, at: index, among: widgets.offered)
    }
}

/// A widget held by the pointer, and the order a drop would give.
private struct StageDrag {
    let widget: DockWidget
    let origin: CGRect
    let translation: CGSize
    let placements: [DockWidgetPlacement]
}

private struct StageButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? 0.06 : 0)
    }
}

extension DockWidgets {
    /// The widgets the owner can place: one whose app part is missing stays out of sight.
    var offered: [DockWidgetPlacement] { placements.filter { isAvailable($0.widget) } }
}

/// The settings of one widget, to place in a form.
public struct DockWidgetSections: View {
    private let widgets: DockWidgets
    private let widget: DockWidget

    public init(widgets: DockWidgets, widget: DockWidget) { (self.widgets, self.widget) = (widgets, widget) }

    public var body: some View {
        if let placement = widgets.placements.first(where: { $0.widget == widget }) {
            Section {
                Picker("Taille", selection: choice(placement.form) { $0.form = $1 }) { ForEach(DockWidgetForm.allCases) { Text($0.title).tag($0) } }
                Picker("Côté du Dock", selection: choice(placement.side) { $0.side = $1 }) { ForEach(DockSide.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented)
            } header: {
                Text(widget.title)
                Spacer()
                Toggle(isOn: choice(placement.isShown) { $0.isShown = $1 }) { Text(widget.title) }.toggleStyle(.switch).labelsHidden()
            } footer: {
                if widgets.leftOut.contains(widget) { Text("Pas assez de place à côté du Dock pour l’instant.") }
            }
            options
        }
    }

    @ViewBuilder private var options: some View {
        switch widget {
        case .stats: Section { DockStatsOptions(widgets: widgets) }
        case .calendar: Section { DockCalendarOptions(agenda: widgets.agenda) }
        case .music: Section { DockMusicOptions(widgets: widgets) }
        case .weather: Section { DockWeatherOptions(widgets: widgets) }
        case .batteries, .vpn: EmptyView()
        }
    }

    private func choice<Value>(_ value: Value, _ change: @escaping (inout DockWidgetPlacement, Value) -> Void) -> Binding<Value> {
        Binding(get: { value }, set: { new in widgets.update(widget) { change(&$0, new) } })
    }
}

#Preview {
    @Previewable @State var selection = DockWidget.stats
    let widgets = DockWidgets(monitor: Monitor(), historyFolder: .temporaryDirectory)
    Form {
        DockWidgetsStage(widgets: widgets, selection: $selection) { Color.indigo }
        DockWidgetSections(widgets: widgets, widget: selection)
    }
    .formStyle(.grouped).frame(width: 860, height: 700)
}
