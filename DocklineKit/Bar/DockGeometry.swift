import CoreGraphics

/// Where the Dock stands, in AppKit coordinates (origin at the bottom left of the primary screen).
nonisolated struct DockGeometry: Equatable {
    enum Edge { case bottom, left, right }

    var frame: CGRect
    var screen: CGRect
    var edge: Edge

    /// The gap between the Dock and the widgets, and between the widgets and the screen's sides.
    static let gap: CGFloat = 10

    /// By the side that touches the edge of the screen: a magnified tile grows away from it.
    static func plate(_ list: CGRect, onLineOf tile: CGRect, edge: Edge) -> CGRect {
        switch edge {
        case .bottom: list.offsetBy(dx: 0, dy: tile.minY - list.minY)
        case .left: list.offsetBy(dx: tile.minX - list.minX, dy: 0)
        case .right: list.offsetBy(dx: tile.maxX - list.maxX, dy: 0)
        }
    }

    /// False in a full-screen space, which pushes it off the screen, and on its way there and back.
    var isInPlace: Bool { screen.contains(frame) && gapToEdge < 20 }

    /// How far a Dock found at `other` has slid off its edge from here, on its way to a full-screen space or back; nil when it
    /// has not. Its widgets go down as far: they stand at the bottom of the screen whatever its edge.
    func descent(to other: CGRect) -> CGFloat? {
        let slide = switch edge {
        case .bottom: frame.minY - other.minY
        case .left: frame.minX - other.minX
        case .right: other.maxX - frame.maxX
        }
        return slide > 0 ? min(slide, depth) : nil
    }

    /// How far the widgets go down to leave the screen.
    var depth: CGFloat { strip(.left).maxY - screen.minY }

    /// Hidden below its own screen, the Dock can lie inside a display placed under it, far from that display's edge.
    private var gapToEdge: CGFloat {
        switch edge {
        case .bottom: abs(frame.minY - screen.minY)
        case .left: abs(frame.minX - screen.minX)
        case .right: abs(screen.maxX - frame.maxX)
        }
    }

    var lengths: [DockSide: CGFloat] { [.left: strip(.left).width, .right: strip(.right).width] }

    /// The strip free for the widgets on one side: beside a bottom Dock, on its line. A side Dock leaves no room beside it,
    /// so both strips share the bottom edge of the rest of the screen, at the Dock's own thickness.
    func strip(_ side: DockSide) -> CGRect {
        switch edge {
        case .bottom:
            let minX = side == .left ? screen.minX + Self.gap : frame.maxX + Self.gap
            let maxX = side == .left ? frame.minX - Self.gap : screen.maxX - Self.gap
            return CGRect(x: minX, y: frame.minY, width: max(0, maxX - minX), height: frame.height)
        case .left, .right:
            let minX = (edge == .left ? frame.maxX : screen.minX) + Self.gap
            let maxX = (edge == .right ? frame.minX : screen.maxX) - Self.gap
            let half = max(0, (maxX - minX - Self.gap) / 2)
            return CGRect(x: side == .left ? minX : maxX - half, y: screen.minY + 5, width: half, height: frame.width)
        }
    }
}
