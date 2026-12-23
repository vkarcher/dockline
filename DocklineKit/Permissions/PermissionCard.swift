import SwiftUI

/// What the card shows, and the button pressed on it.
@Observable
final class PermissionCard {
    let list: PrivacySettings
    let offersSkip: Bool
    var isGranted = false
    var arrow = "arrow.up"
    var outcome: PermissionOutcome?

    init(list: PrivacySettings, offersSkip: Bool) {
        self.list = list
        self.offersSkip = offersSkip
    }
}

struct PermissionCardView: View {
    let card: PermissionCard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: card.isGranted ? "checkmark.circle.fill" : card.arrow)
                    .font(.title3.weight(.semibold)).foregroundStyle(card.isGranted ? AnyShapeStyle(.green) : AnyShapeStyle(.tint))
                    .contentTransition(.symbolEffect(.replace)).frame(width: 22).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !card.isGranted {
                    Button("Fermer", systemImage: "xmark") { card.outcome = .stopped }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).font(.callout.weight(.semibold))
                }
            }
            if card.offersSkip, !card.isGranted {
                Button("Passer") { card.outcome = .skipped }.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(16)
        .frame(width: 330)
        .modifier(DockSurface(radius: 22))
    }

    private var title: String {
        if card.isGranted { return String(localized: "C’est autorisé") }
        // macOS 27.3 opens the page above this list, whatever the address.
        if card.list == .allFiles { return String(localized: "Active \(HostApp.name) dans « Accès complet au disque »") }
        // This list has no switch since macOS 27.3: an app in it is allowed.
        if card.list == .accessibility { return String(localized: "Ajoute \(HostApp.name) avec le bouton +") }
        return String(localized: "Active \(HostApp.name) dans la liste")
    }

    private var detail: String? {
        guard card.list.acceptsApps, !card.isGranted else { return nil }
        return card.list == .accessibility ? String(localized: "Dans « Demande récente », ou avec « Choisir une app… ».")
            : String(localized: "Absente ? Ajoute-la avec le bouton +.")
    }
}

#Preview {
    VStack {
        PermissionCardView(card: PermissionCard(list: .allFiles, offersSkip: true))
        PermissionCardView(card: PermissionCard(list: .calendars, offersSkip: false))
    }
    .padding()
}
