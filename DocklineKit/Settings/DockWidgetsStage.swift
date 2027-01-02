import AppKit
import SwiftUI

/// The Dock and its widgets at their real proportions, drawn over the host's own backdrop: a click picks a widget, a drag moves it.
public struct DockWidgetsStage<Backdrop: View>: View {
    private let widgets: DockWidgets
    @Binding private var selection: DockWidget
    private let backdrop: Backdrop
    @State private var drag: StageDrag?
    @State private var hovered: DockWidget?
    /// Held above the Dock long enough for a drop to remove it.
    @State private var isRemoving = false
    /// Falls back by itself when macOS takes the drag away, which ends no gesture.
    @GestureState private var isHeld = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var height: CGFloat { 190 }
    /// Leaves room for the names.
    private static var bottom: CGFloat { height - 40 }
    /// How far above its place a widget leaves the Dock.
    private static var lift: CGFloat { 50 }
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
                if let drag, !isRemoving, let slot = layout.frames[drag.widget] { landing(slot, layout).transition(.opacity) }
                ForEach(DockSide.allCases.flatMap { side in widgets.offered.filter { $0.side == side } }) { offered in
                    tile(placements.first { $0.widget == offered.widget } ?? offered, layout, width: proxy.size.width)
                }
                ring(layout).zIndex(2)
                if let notice = drag == nil ? widgets.roomNotice : drag?.notice {
                    StageLabel(text: notice.text).frame(maxWidth: .infinity).padding(.top, 12).transition(.opacity).zIndex(3)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .coordinateSpace(Self.space)
            .animation(motion(.easeOut(duration: 0.15)), value: drag == nil)
            .animation(.easeOut(duration: 0.2), value: drag == nil ? widgets.roomNotice : drag?.notice)
            .animation(motion(.easeOut(duration: 0.15)), value: isRemoving)
        }
        .frame(height: Self.height)
        .onChange(of: isHeld) { if !isHeld { drag = nil } }
        .task(id: drag?.isAway == true) {
            isRemoving = false
            guard drag?.isAway == true else { return }
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { isRemoving = true }
        }
        .onDisappear { widgets.roomNotice = nil }
        .task(id: widgets.roomNotices) {
            guard let notice = widgets.roomNotice else { return }
            AccessibilityNotification.Announcement(String(localized: notice.text)).post()
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { widgets.roomNotice = nil }
        }
        .background { Color.clear.overlay { backdrop }.clipped() }
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
        .sensoryFeedback(trigger: drag?.placements) { $0 != nil && $1 != nil ? .alignment : nil }
        .sensoryFeedback(.levelChange, trigger: isRemoving) { $1 }
    }

    private func motion(_ animation: Animation) -> Animation? { reduceMotion ? nil : animation }

    /// The host learns of a dragged widget at the drop: its settings would hold the pointer back.
    private var chosen: DockWidget { drag?.widget ?? selection }

    /// The others make way, the dropped one settles.
    private var settling: Animation? { motion(.spring(duration: 0.38, bounce: 0.22)) }

    /// Under the pointer while it is dragged, else at its place.
    private func frame(of widget: DockWidget, _ layout: StageLayout) -> CGRect {
        guard let drag, drag.widget == widget else { return layout.frames[widget] ?? .zero }
        let width = layout.frames[widget]?.width ?? drag.origin.width
        return CGRect(x: drag.origin.midX + drag.translation.width - width / 2, y: drag.origin.minY + drag.translation.height, width: width, height: drag.origin.height)
    }

    /// Above the widget, else under it, and never out of the picture.
    private func labelOffset(_ frame: CGRect) -> CGFloat { frame.minY >= 44 ? -32 : max(frame.height + 6, 10 - frame.minY) }

    /// Keeps the pointer on the same part of a widget that turns compact.
    private func shift(of widget: DockWidget, width: CGFloat) -> CGFloat {
        guard let drag, drag.widget == widget else { return 0 }
        return drag.grip * (1 - width / drag.origin.width)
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
                    .opacity(isDragged && isRemoving ? 0.6 : 1)
                    .overlay(alignment: .top) {
                        if isDragged, isRemoving { StageLabel(text: "Supprimer").offset(y: labelOffset(frame)).transition(.opacity) }
                    }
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
            Divider()
            Button(placement.isShown ? "Supprimer du Dock" : "Remettre dans le Dock") { toggle(widget) }
        }
        .accessibilityLabel(Text(widget.title)).accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityAction(named: Text("Vers la gauche")) { step(placement, -1) }
        .accessibilityAction(named: Text("Vers la droite")) { step(placement, 1) }
        .accessibilityAction(named: Text(placement.isShown ? "Supprimer du Dock" : "Remettre dans le Dock")) { toggle(widget) }
        .offset(x: shift(of: widget, width: frame.width))
        .animation(settling, value: placement.form)
        // By its centre, so that a change of size keeps it under the pointer.
        .position(x: frame.midX, y: frame.minY + (frame.height + 23) / 2)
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
            .offset(x: shift(of: chosen, width: frame.width))
            .animation(settling, value: frame.width)
            .position(x: frame.midX, y: frame.midY)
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
        .accessibilityHidden(true)
    }

    // MARK: - Moving

    private func moving(_ widget: DockWidget, _ layout: StageLayout, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: Self.space)
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
            .onChanged { value in
                guard let origin = drag?.origin ?? layout.frames[widget] else { return }
                // Taken out of the picture or above the Dock, it goes back where it was.
                let isLifted = value.translation.height < -Self.lift
                let isInside = CGRect(x: 0, y: 0, width: width, height: Self.height).insetBy(dx: -12, dy: -12).contains(value.location)
                let grip = value.startLocation.x - origin.midX
                let order = !isInside || isLifted ? widgets.placements
                    : StageLayout.nearest(widget, width: width, placements: widgets.placements, offered: widgets.offered) { order, layout in
                        // The place of the widget as it would be drawn there: compact, it stays under the pointer.
                        let settled = widgets.settled(order, changing: widget)
                        let frame = layout(settled.notice.isRefusal ? order : settled.order), drawn = grip * (1 - frame.width / origin.width)
                        return abs(frame.midX - origin.midX - value.translation.width - drawn)
                    }
                let settled = widgets.settled(order, changing: widget)
                drag = StageDrag(widget: widget, origin: origin, grip: grip, translation: value.translation,
                                 placements: settled.order, notice: settled.notice, isAway: isLifted && widgets.isShown(widget))
            }
            .onEnded { _ in
                withAnimation(settling) {
                    if let drag, drag.isAway, isRemoving {
                        widgets.setShown(drag.widget, false)
                    } else if let drag {
                        widgets.roomNotice = drag.notice
                        if drag.placements != widgets.placements { widgets.placements = drag.placements }
                    }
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
        widgets.place(widgets.placements.moving(widget, to: side, at: index, among: widgets.offered), changing: widget)
    }

    private func toggle(_ widget: DockWidget) {
        selection = widget
        var order = widgets.placements
        guard let index = order.firstIndex(where: { $0.widget == widget }) else { return }
        order[index].isShown.toggle()
        widgets.place(order, changing: widget)
    }
}

/// A widget held by the pointer, and the order a drop would give.
private struct StageDrag {
    let widget: DockWidget
    let origin: CGRect
    /// From its centre to the pointer that took it.
    let grip: CGFloat
    let translation: CGSize
    let placements: [DockWidgetPlacement]
    let notice: RoomNotice?
    let isAway: Bool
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
    /// A choice without room for it: its control shows it a moment, then goes back, which it would not do for a value that never changed.
    @State private var refused: DockWidgetPlacement?

    public init(widgets: DockWidgets, widget: DockWidget) { (self.widgets, self.widget) = (widgets, widget) }

    public var body: some View {
        if let placement = refused ?? widgets.placements.first(where: { $0.widget == widget }) {
            Section {
                Picker("Taille", selection: choice(placement.form) { $0.form = $1 }) { ForEach(DockWidgetForm.allCases) { Text($0.title).tag($0) } }
                Picker("Côté du Dock", selection: choice(placement.side) { $0.side = $1 }) { ForEach(DockSide.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented)
            } header: {
                Text(widget.title)
                    .task(id: refused) {
                        try? await Task.sleep(for: .milliseconds(300))
                        if !Task.isCancelled { refused = nil }
                    }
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
        case .batteries, .vpn, .appInstaller, .scenes, .atelier: EmptyView()
        }
    }

    private func choice<Value>(_ value: Value, _ change: @escaping (inout DockWidgetPlacement, Value) -> Void) -> Binding<Value> {
        Binding(get: { value }, set: { new in
            var order = widgets.placements
            guard let index = order.firstIndex(where: { $0.widget == widget }) else { return }
            change(&order[index], new)
            widgets.place(order, changing: widget)
            if widgets.roomNotice.isRefusal { refused = order[index] }
        })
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
