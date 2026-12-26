import CoreGraphics

/// Where the widgets and the Dock stand on the stage: the proportions of the real bar, centred.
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
        let full = CGFloat(placements.count { $0.form == .full }), compact = CGFloat(placements.count) - full
        let room = width - 2 * Self.margin - Self.spacing * CGFloat(placements.count), fullRatio = DockWidgetMetrics.fullWidth / DockBarSize.reference
        // Like the real Dock, no widget changes the height of the others; the full ones share what is left.
        let height = min(max(width * 0.052, Self.heights.lowerBound), Self.heights.upperBound)
        let widest = full > 0 ? (room - height * (compact + Self.dockRatio)) / full : 0
        let size = DockBarSize(height: height, fullWidth: max(height, min(height * fullRatio, widest)))

        let widths = placements.map { size.width($0.form) }, dockWidth = height * Self.dockRatio
        var x = (width - widths.reduce(dockWidth, +) - Self.spacing * CGFloat(placements.count)) / 2
        func next(_ width: CGFloat) -> CGRect {
            defer { x += width + Self.spacing }
            return CGRect(x: x, y: bottom - height, width: width, height: height)
        }
        var frames: [DockWidget: CGRect] = [:]
        for placement in placements where placement.side == .left { frames[placement.widget] = next(size.width(placement.form)) }
        let dock = next(dockWidth)
        for placement in placements where placement.side == .right { frames[placement.widget] = next(size.width(placement.form)) }
        (self.size, self.dock, self.frames) = (size, dock, frames)
    }

    /// The order in which `widget` would rest the closest to `x`, its centre under the pointer.
    static func nearest(_ widget: DockWidget, to x: CGFloat, width: CGFloat, placements: [DockWidgetPlacement], offered: [DockWidgetPlacement]) -> [DockWidgetPlacement] {
        let names = Set(offered.map(\.widget))
        let orders = DockSide.allCases.flatMap { side in
            (0...offered.count { $0.side == side && $0.widget != widget }).map { placements.moving(widget, to: side, at: $0, among: offered) }
        }
        func distance(_ order: [DockWidgetPlacement]) -> CGFloat {
            let layout = StageLayout(width: width, bottom: 0, placements: order.filter { names.contains($0.widget) })
            return abs((layout.frames[widget]?.midX ?? .infinity) - x)
        }
        let best = orders.map { ($0, distance($0)) }.min { $0.1 < $1.1 }?.0 ?? placements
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
