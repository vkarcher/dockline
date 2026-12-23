import SwiftUI

/// Every size of the bar and its drawers, in one place. Those of the widgets themselves follow the
/// Dock's height (`DockBarSize`); a drawer keeps its own.
nonisolated enum DockWidgetMetrics {
    static let spacing: CGFloat = 10
    static let fullWidth: CGFloat = 280
    /// Room for the edge of the glass, which the window would crop.
    static let barMargin: CGFloat = 8
    static let drawerHeight: CGFloat = 215
    static let glanceHeight: CGFloat = 135
    static let statsGlanceHeight: CGFloat = 143
    /// The six weeks of a month, and the events of a day under them.
    static let monthHeight: CGFloat = 330
    static let searchHeight: CGFloat = 34
    /// The window never resizes: a drawer whose content grows does it inside, upward from its widget.
    static let drawerWindowHeight: CGFloat = 460
    static let drawerGap: CGFloat = 9
    static let drawerRadius: CGFloat = 16
    static let drawerPadding: CGFloat = 13
    /// The text of a page stands a little inside its tabs.
    static let textInset: CGFloat = 20
    /// Room for the drawer's shadow, which its window would crop.
    static let drawerMargin: CGFloat = 20

    /// Where a widget stands on screen.
    static func frame(of widget: DockWidget, in placements: [DockWidgetPlacement], side: DockSide, _ geometry: DockGeometry, size: DockBarSize) -> CGRect? {
        guard let index = placements.firstIndex(where: { $0.widget == widget }) else { return nil }
        let bar = barFrame(for: placements, side: side, in: geometry, size: size)
        let offset = index == 0 ? 0 : size.width(placements[..<index]) + spacing
        return CGRect(x: bar.minX + offset, y: bar.minY, width: size.width(placements[index].form), height: bar.height)
    }

    /// Centred on its widget, but no further than the ends of the bar.
    static func drawerX(over widget: CGRect, bar: CGRect, screen: CGRect) -> CGFloat {
        let x = bar.width >= fullWidth ? bar.clampedX(centering: fullWidth, on: widget.midX, margin: 0) : widget.midX - fullWidth / 2
        return min(max(x, screen.minX + DockGeometry.gap), screen.maxX - DockGeometry.gap - fullWidth)
    }

    /// The Dock's own corners, which follow its height.
    static func radius(height: CGFloat) -> CGFloat { height * 0.34 }

    /// Both sides hug the Dock, so the widgets read as its continuation.
    static func hugsTrailing(_ side: DockSide, in geometry: DockGeometry) -> Bool {
        geometry.edge == .bottom && side == .left || geometry.edge != .bottom && side == .right
    }

    static func barFrame(for placements: [DockWidgetPlacement], side: DockSide, in geometry: DockGeometry, size: DockBarSize) -> CGRect {
        let strip = geometry.strip(side), width = size.width(placements)
        return CGRect(x: hugsTrailing(side, in: geometry) ? strip.maxX - width : strip.minX, y: strip.minY, width: width, height: strip.height)
    }
}
