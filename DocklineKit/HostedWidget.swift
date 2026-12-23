import SwiftUI

/// A widget whose content belongs to the app that carries the kit; the bar gives it its plate, its size and its drawer.
public struct HostedWidget {
    let tile: (_ isCompact: Bool) -> AnyView
    let drawer: () -> AnyView

    public init(@ViewBuilder tile: @escaping (_ isCompact: Bool) -> some View, @ViewBuilder drawer: @escaping () -> some View) {
        self.tile = { AnyView(tile($0)) }
        self.drawer = { AnyView(drawer()) }
    }
}
