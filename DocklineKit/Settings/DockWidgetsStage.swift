import AppKit
import SwiftUI

/// The Dock and its widgets, drawn over the host's own backdrop: a click picks a widget, a drag moves it.
public struct DockWidgetsStage<Backdrop: View>: View {
    private let widgets: DockWidgets
    @Binding private var selection: DockWidget
    private let backdrop: Backdrop
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(widgets: DockWidgets, selection: Binding<DockWidget>, @ViewBuilder backdrop: () -> Backdrop) {
        self.widgets = widgets
        _selection = selection
        self.backdrop = backdrop()
    }

    public var body: some View {
        GeometryReader { proxy in
            let row = StageRow(width: proxy.size.width, placements: widgets.offered)
            HStack(alignment: .top, spacing: StageRow.spacing) {
                ForEach(row.left) { tile($0, row) }
                dock(row)
                ForEach(row.right) { tile($0, row) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 12)
            .contentShape(.rect)
            .dropDestination(for: String.self) { items, point in
                guard let widget = items.first.flatMap(DockWidget.init(rawValue:)) else { return false }
                let place = row.place(at: point.x, moving: widget)
                move(widget, to: place.side, at: place.index)
                return true
            }
        }
        .frame(height: 158)
        .background { Color.clear.overlay { backdrop }.clipped() }
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
    }

    private func tile(_ placement: DockWidgetPlacement, _ row: StageRow) -> some View {
        let widget = placement.widget, isChosen = widget == selection, radius = DockWidgetMetrics.radius(height: row.side)
        return Button { selection = widget } label: {
            VStack(spacing: 8) {
                DockWidgetContent(widgets: widgets, placement: .init(widget: widget, side: placement.side, form: .compact))
                    .environment(\.dockScale, row.side / DockBarSize.reference)
                    .allowsHitTesting(false)
                    .dockForeground()
                    .frame(width: row.side, height: row.side)
                    .clipShape(.rect(cornerRadius: radius, style: .continuous))
                    .modifier(DockSurface(radius: radius))
                    .saturation(placement.isShown ? 1 : 0).opacity(placement.isShown ? 1 : 0.45)
                    .overlay {
                        if isChosen { RoundedRectangle(cornerRadius: radius + 4, style: .continuous).inset(by: -4).strokeBorder(.tint, lineWidth: 3) }
                    }
                Text(widget.title).font(.system(size: 11.5, weight: isChosen ? .bold : .medium)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 3).lineLimit(1).fixedSize().frame(width: row.side, height: 14)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .draggable(widget.rawValue)
        .contextMenu {
            Button("Vers la gauche") { step(placement, -1) }
            Button("Vers la droite") { step(placement, 1) }
        }
        .accessibilityLabel(Text(widget.title)).accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityAction(named: Text("Vers la gauche")) { step(placement, -1) }
        .accessibilityAction(named: Text("Vers la droite")) { step(placement, 1) }
    }

    private func dock(_ row: StageRow) -> some View {
        HStack(spacing: row.side * 0.11) {
            ForEach(["com.apple.finder", "com.apple.mail", "com.apple.iCal", "com.apple.systempreferences"], id: \.self) { id in
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: row.side * 0.77, height: row.side * 0.77)
                }
            }
        }
        .frame(width: row.dockWidth, height: row.side)
        .modifier(DockSurface(radius: DockWidgetMetrics.radius(height: row.side)))
        .accessibilityHidden(true)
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
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { widgets.placements = widgets.placements.moving(widget, to: side, at: index, among: widgets.offered) }
    }
}

/// Where the tiles stand, centred with the Dock between the two sides.
nonisolated struct StageRow {
    static let spacing: CGFloat = 10
    let left, right: [DockWidgetPlacement]
    let side: CGFloat
    let width: CGFloat

    init(width: CGFloat, placements: [DockWidgetPlacement]) {
        self.width = width
        left = placements.filter { $0.side == .left }
        right = placements.filter { $0.side == .right }
        let count = CGFloat(placements.count)
        // The Dock is as wide as 3.7 tiles.
        side = max(36, min(70, (width - 24 - count * Self.spacing) / (count + 3.7)))
    }

    var dockWidth: CGFloat { side * 3.7 }

    /// The side, and the rank on it, a widget dropped there takes.
    func place(at x: CGFloat, moving widget: DockWidget) -> (side: DockSide, index: Int) {
        let step = side + Self.spacing, start = (width - step * CGFloat(left.count + right.count) - dockWidth) / 2
        let dockStart = start + step * CGFloat(left.count)
        let isLeft = x < dockStart + dockWidth / 2, first = isLeft ? start : dockStart + dockWidth + Self.spacing
        let passed = (isLeft ? left : right).enumerated().filter { $0.element.widget != widget && x > first + step * CGFloat($0.offset) + side / 2 }
        return (isLeft ? .left : .right, passed.count)
    }
}

nonisolated extension [DockWidgetPlacement] {
    /// `index` counts the offered widgets of that side, without the one that moves.
    func moving(_ widget: DockWidget, to side: DockSide, at index: Int, among offered: [DockWidgetPlacement]) -> [DockWidgetPlacement] {
        guard var moved = first(where: { $0.widget == widget }) else { return self }
        moved.side = side
        var others = filter { $0.widget != widget }
        let neighbours = offered.filter { $0.side == side && $0.widget != widget }
        let next = neighbours.indices.contains(index) ? neighbours[index].widget : nil
        others.insert(moved, at: next.flatMap { next in others.firstIndex { $0.widget == next } } ?? others.endIndex)
        return others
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
