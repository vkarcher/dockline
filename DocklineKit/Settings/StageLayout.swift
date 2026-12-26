import CoreGraphics

/// Where the widgets and the Dock stand on the stage: the proportions of the real bar, around a Dock that never moves.
nonisolated struct StageLayout: Equatable {
    let size: DockBarSize
    let dock: CGRect
    let frames: [DockWidget: CGRect]

    private static let spacing: CGFloat = 9
    private static let margin: CGFloat = 26
    /// Three icons, against the height of the bar.
    private static let dockRatio: CGFloat = 2.7
    private static let heights: ClosedRange<CGFloat> = 34...52

    /// `bottom` is where the bar rests.
    init(width: CGFloat, bottom: CGFloat, placements: [DockWidgetPlacement]) {
        let fullRatio = DockWidgetMetrics.fullWidth / DockBarSize.reference
        // Like the real Dock, no widget changes the height of the others; the full ones share what is left on their side.
        let height = min(max(width * 0.052, Self.heights.lowerBound), Self.heights.upperBound)
        let dock = CGRect(x: (width - height * Self.dockRatio) / 2, y: bottom - height, width: height * Self.dockRatio, height: height)
        let widest = DockSide.allCases.compactMap { side -> CGFloat? in
            let forms = placements.filter { $0.side == side }.map(\.form), full = CGFloat(forms.count { $0 == .full }), count = CGFloat(forms.count)
            return full > 0 ? (dock.minX - Self.margin - Self.spacing * count - height * (count - full)) / full : nil
        }.min() ?? 0
        let size = DockBarSize(height: height, fullWidth: max(height, min(height * fullRatio, widest)))

        var frames: [DockWidget: CGRect] = [:]
        var x = dock.minX
        for placement in placements.reversed() where placement.side == .left {
            x -= Self.spacing + size.width(placement.form)
            frames[placement.widget] = CGRect(x: x, y: dock.minY, width: size.width(placement.form), height: height)
        }
        x = dock.maxX
        for placement in placements where placement.side == .right {
            frames[placement.widget] = CGRect(x: x + Self.spacing, y: dock.minY, width: size.width(placement.form), height: height)
            x += Self.spacing + size.width(placement.form)
        }
        (self.size, self.dock, self.frames) = (size, dock, frames)
    }

    /// The order in which `widget` would rest the closest to where it is held: `distance` measures it for an order, from its frame on the stage.
    static func nearest(_ widget: DockWidget, width: CGFloat, placements: [DockWidgetPlacement], offered: [DockWidgetPlacement],
                        distance: ([DockWidgetPlacement], ([DockWidgetPlacement]) -> CGRect) -> CGFloat) -> [DockWidgetPlacement] {
        let names = Set(offered.map(\.widget))
        let orders = DockSide.allCases.flatMap { side in
            (0...offered.count { $0.side == side && $0.widget != widget }).map { placements.moving(widget, to: side, at: $0, among: offered) }
        }
        func frame(_ order: [DockWidgetPlacement]) -> CGRect {
            StageLayout(width: width, bottom: 0, placements: order.filter { names.contains($0.widget) }).frames[widget] ?? .zero
        }
        let best = orders.map { ($0, distance($0, frame)) }.min { $0.1 < $1.1 }?.0 ?? placements
        // Back at its place, it must not step over a widget the stage does not show.
        return DockSide.allCases.allSatisfy { side in best.filter { names.contains($0.widget) && $0.side == side } == offered.filter { $0.side == side } } ? placements : best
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
