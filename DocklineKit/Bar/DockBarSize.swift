import SwiftUI

/// The widgets grow and shrink with the Dock, contents included: their sizes are written for the default one, 48 pt high.
nonisolated struct DockBarSize: Equatable {
    var height: CGFloat = reference
    var fullWidth = DockWidgetMetrics.fullWidth

    static let reference: CGFloat = 48

    init() {}

    init(height: CGFloat, fullWidth: CGFloat? = nil) {
        self.height = height
        self.fullWidth = fullWidth ?? DockWidgetMetrics.fullWidth * height / Self.reference
    }

    /// A tall Dock leaves less room beside it: the full widgets then share what there is, rather than lose one of them.
    init(height: CGFloat, holding placements: [DockWidgetPlacement], lengths: [DockSide: CGFloat]) {
        self.init(height: height)
        let widest = DockSide.allCases.compactMap { side -> CGFloat? in
            let forms = placements.filter { $0.side == side }.map(\.form), full = forms.count { $0 == .full }
            guard full > 0, let length = lengths[side] else { return nil }
            return (length - height * CGFloat(forms.count - full) - DockWidgetMetrics.spacing * CGFloat(forms.count - 1)) / CGFloat(full)
        }.min()
        if let widest { fullWidth = min(fullWidth, max(widest, DockWidgetMetrics.fullWidth)) }
    }

    func width(_ form: DockWidgetForm) -> CGFloat { form == .compact ? height : fullWidth }

    func width(_ placements: some Collection<DockWidgetPlacement>) -> CGFloat {
        placements.reduce(0) { $0 + width($1.form) } + DockWidgetMetrics.spacing * CGFloat(max(placements.count - 1, 0))
    }

    /// What multiplies every size inside a widget.
    func scale(_ form: DockWidgetForm) -> CGFloat {
        let byHeight = height / Self.reference
        return form == .compact ? byHeight : min(byHeight, fullWidth / DockWidgetMetrics.fullWidth)
    }
}

extension EnvironmentValues {
    @Entry public var dockScale: CGFloat = 1
}

extension View {
    /// A font drawn at its final size: scaling the drawing instead would blur it.
    public func dockFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View { modifier(DockFont(size: size, weight: weight)) }
}

private struct DockFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    @Environment(\.dockScale) private var scale

    func body(content: Content) -> some View { content.font(.system(size: size * scale, weight: weight)) }
}
