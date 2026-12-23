#if DEBUG
import SwiftUI

/// The guide's card for each list, then once granted.
enum PermissionRenders {
    static var cards: some View {
        VStack(spacing: 16) {
            ForEach(PrivacySettings.allCases, id: \.self) { PermissionCardView(card: PermissionCard(list: $0, offersSkip: $0 == .allFiles)) }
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
