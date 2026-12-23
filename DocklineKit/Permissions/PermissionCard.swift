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

    private var title: String { card.isGranted ? String(localized: "C’est autorisé") : card.list.guidance.title }

    private var detail: String? { card.isGranted ? nil : card.list.guidance.detail }
}

private extension PrivacySettings {
    /// What to do on the page, as macOS 27.3 draws it: no two are alike.
    var guidance: (title: String, detail: String) {
        let app = HostApp.name
        let isMissing = String(localized: "Absente ? Ajoute-la avec le bouton +.")
        return switch self {
        // No switch in this list: an app in it is allowed.
        case .accessibility: (String(localized: "Ajoute \(app) avec le bouton +"), String(localized: "Dans « Demande récente », ou avec « Choisir une app… »."))
        // The address stops at the page above the list.
        case .allFiles: (String(localized: "Ouvre « Accès complet au disque »"), String(localized: "Puis active \(app), ou ajoute-la avec le bouton +."))
        case .automation: (String(localized: "Déplie \(app), puis active Musique"), String(localized: "Ou Spotify, si tu l’utilises."))
        case .calendars: (String(localized: "Active \(app)"), String(localized: "Dans « Options… », choisis l’accès complet."))
        case .screenRecording: (String(localized: "Active \(app) dans la première liste"), isMissing)
        case .audioCapture: (String(localized: "Active \(app) dans la deuxième liste"), String(localized: "Plus bas : « Enregistrement des sons du système uniquement »."))
        case .mediaLibrary: (String(localized: "Active \(app) dans la liste"), isMissing)
        case .location: (String(localized: "Active \(app) dans la liste"), String(localized: "Et « Service de localisation », en haut, s’il est coupé."))
        case .notifications: (String(localized: "Active « Autoriser les notifications »"), String(localized: "Le premier interrupteur, en haut de la page."))
        }
    }
}

#Preview {
    VStack {
        PermissionCardView(card: PermissionCard(list: .allFiles, offersSkip: true))
        PermissionCardView(card: PermissionCard(list: .calendars, offersSkip: false))
    }
    .padding()
}
