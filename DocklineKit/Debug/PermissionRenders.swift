#if DEBUG
import SwiftUI

/// The guide's card in each of its states.
enum PermissionRenders {
    static var cards: some View {
        VStack(spacing: 16) {
            PermissionCardView(card: PermissionCard(list: .allFiles, offersSkip: true))
            PermissionCardView(card: PermissionCard(list: .allFiles, offersSkip: false))
            PermissionCardView(card: PermissionCard(list: .accessibility, offersSkip: false))
            PermissionCardView(card: granted)
        }
        .padding(24).environment(\.drawsFlatSurfaces, true)
    }

    private static var granted: PermissionCard {
        let card = PermissionCard(list: .allFiles, offersSkip: false)
        card.isGranted = true
        return card
    }
}
#endif
