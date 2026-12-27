import AppKit
import SwiftUI

/// Clicks count at once, without a first one to bring the app forward.
public final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The widgets of one side, on the Dock's line. Out of the spaces, as the Dock: they rise over the app one leaves instead
/// of arriving with the desktop.
final class DockBarPanel: OverlayPanel {
    init() {
        super.init(level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1),
                   behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary])
    }

    override var canBecomeKey: Bool { false }

    /// The content goes down inside the window: macOS places windows on whole points, which shows in a slow slide.
    func lower(by descent: CGFloat) {
        guard let content = contentView?.subviews.first else { return }
        let origin = CGPoint(x: 0, y: -(descent * backingScaleFactor).rounded() / backingScaleFactor)
        if content.frame.origin != origin { content.setFrameOrigin(origin) }
    }
}

/// Places one panel per side and tells whether they can be seen.
final class DockBarController {
    private unowned let widgets: DockWidgets
    private var panels: [DockSide: DockBarPanel] = [:]
    private lazy var slide = DesktopSlide { [weak self] in self?.desktopDidMove() }
    private(set) var isInSight = false
    private var geometry: DockGeometry?
    private var descent: CGFloat = 0
    private lazy var drawer = DockDrawerController(widgets: widgets)

    init(widgets: DockWidgets) { self.widgets = widgets }

    /// The bars go down with the Dock.
    func update(_ laidOut: [DockSide: [DockWidgetPlacement]], geometry: DockGeometry?, descent: CGFloat) {
        (self.geometry, self.descent) = (geometry, descent)
        if descent > 0 { drawer.close() }
        for side in DockSide.allCases {
            guard geometry != nil, laidOut[side]?.isEmpty == false else {
                panels.removeValue(forKey: side)?.close()
                continue
            }
            if panels[side] == nil { panels[side] = makePanel(side) }
        }
        slide.watch(panels.isEmpty ? nil : geometry?.screen)
        isInSight = slide.isInSight
        place()
        if let widget = drawer.widget { drawer.widgetDidMove(to: anchor(of: widget)) }
    }

    /// Away from the desktops they stay under the screen, even when the pointer calls the Dock over a full-screen app: nothing
    /// tells when it leaves again.
    private func place() {
        guard let geometry else { return }
        let margin = DockWidgetMetrics.barMargin, isAway = !isInSight && !slide.isFollowing
        let descent = slide.progress.map { $0 * geometry.depth } ?? (isInSight ? descent : geometry.depth)
        for (side, panel) in panels {
            // The whole strip, transparent and open to clicks around the widgets: they can grow and move inside it.
            let frame = geometry.strip(side).insetBy(dx: -margin, dy: -margin).offsetBy(dx: 0, dy: isAway ? -geometry.depth - margin : 0)
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            panel.lower(by: descent)
            if !panel.isVisible {
                panel.orderFrontRegardless()
                WindowServer.holdStill(CGWindowID(panel.windowNumber))
            }
        }
    }

    private func side(of widget: DockWidget) -> DockSide? { widgets.laidOut.first { $0.value.contains { $0.widget == widget } }?.key }

    private func anchor(of widget: DockWidget) -> DockDrawerController.Anchor? {
        guard let geometry, let side = side(of: widget), let placements = widgets.laidOut[side],
              let frame = DockWidgetMetrics.frame(of: widget, in: placements, side: side, geometry, size: widgets.barSize) else { return nil }
        return .init(widget: frame, bar: DockWidgetMetrics.barFrame(for: placements, side: side, in: geometry, size: widgets.barSize), screen: geometry.screen)
    }

    func openDrawer(_ widget: DockWidget) { if drawer.widget != widget { advanceDrawer(widget) } }

    func advanceDrawer(_ widget: DockWidget) {
        guard let anchor = anchor(of: widget) else { return }
        drawer.advance(widget, above: anchor)
    }

    private func makePanel(_ side: DockSide) -> DockBarPanel {
        let panel = DockBarPanel()
        let host = FirstMouseHostingView(rootView: DockBarView(widgets: widgets, side: side) { [weak self] in self?.advanceDrawer($0) })
        // The Dock sets the size of the window, never its content.
        host.sizingOptions = []
        let container = NSView()
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        panel.contentView = container
        return panel
    }

    private func desktopDidMove() {
        let wasInSight = isInSight
        isInSight = slide.isInSight
        widgets.desktopDidMove(isSliding: slide.progress != nil)
        if slide.progress ?? 0 > 0 { drawer.close() }
        place()
        guard isInSight != wasInSight else { return }
        // Another space came, without the drawer.
        if !isInSight { drawer.close(animated: false) }
        widgets.visibilityDidChange()
    }
}
