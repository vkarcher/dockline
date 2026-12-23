import AppKit

/// Holds a drawer, flattened to a fifth and sunk onto its widget until it unfolds.
/// Outside SwiftUI: a scale of its own moves the scroll views at each frame, which come to rest 3 pt down (measured on 27.3).
final class UnfoldingView: NSView {
    init(holding content: NSView) {
        super.init(frame: .zero)
        wantsLayer = true
        content.autoresizingMask = [.width, .height]
        addSubview(content)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// From wherever it is, so a drawer closed on its way up turns back.
    func unfold(_ isOpen: Bool) {
        guard let layer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let motion = CASpringAnimation(perceptualDuration: DockDrawerView.duration, bounce: 0)
        motion.keyPath = "sublayerTransform"
        motion.fromValue = layer.animation(forKey: "unfolding") == nil ? transform(unfolded: !isOpen) : layer.presentation()?.sublayerTransform
        let end = transform(unfolded: isOpen)
        motion.toValue = end
        layer.sublayerTransform = end
        layer.add(motion, forKey: "unfolding")
    }

    private func transform(unfolded: Bool) -> CATransform3D {
        guard !unfolded, let layer else { return CATransform3DIdentity }
        // The plate's lower edge stays put; the layer scales about its anchor.
        let edge = DockWidgetMetrics.drawerMargin + DockDrawerController.sink - layer.anchorPoint.y * bounds.height
        let scale = 0.2
        return CATransform3DScale(CATransform3DMakeTranslation(0, edge * (1 - scale) - DockDrawerController.sink, 0), 1, scale, 1)
    }
}
