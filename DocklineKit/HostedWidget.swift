import SwiftUI

/// A widget whose content belongs to the app that carries the kit; the bar gives it its plate, its size and its drawer.
public struct HostedWidget {
    let tile: (_ isCompact: Bool) -> AnyView
    let drawer: () -> AnyView
    /// Its drawer waits for a file: it stays when the pointer leaves to fetch one.
    let takesFiles: Bool

    public init(takesFiles: Bool = false, @ViewBuilder tile: @escaping (_ isCompact: Bool) -> some View, @ViewBuilder drawer: @escaping () -> some View) {
        self.takesFiles = takesFiles
        self.tile = { AnyView(tile($0)) }
        self.drawer = { AnyView(drawer()) }
    }
}
