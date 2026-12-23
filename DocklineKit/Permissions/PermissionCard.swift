import AppKit
import SwiftUI

/// What the card shows, and the button pressed on it.
@Observable
final class PermissionCard {
    let list: PrivacySettings
    let offersSkip: Bool
    var isGranted = false
    /// The window of the « + » button is open.
    var isPicking = false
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
            if card.isPicking, !card.isGranted { AppChip() }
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
        return card.isPicking ? String(localized: "Glisse \(HostApp.name) dans la fenêtre") : card.list.guidance.title
    }

    private var detail: String? {
        if card.isGranted { return nil }
        return card.isPicking ? String(localized: "Puis clique sur « Ajouter ».") : card.list.guidance.detail
    }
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

/// The app itself, to drag as from the Finder. The lists take no file since macOS 27.3, but the window of their « + » button does.
private struct AppChip: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36)
            Text(verbatim: HostApp.name).fontWeight(.medium)
            Spacer()
            Image(systemName: "hand.draw").foregroundStyle(.secondary)
        }
        .padding(8)
        .background(.primary.opacity(0.08), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay { AppDragSource() }
        .accessibilityElement(children: .combine)
    }
}

private struct AppDragSource: NSViewRepresentable {
    func makeNSView(context: Context) -> AppDragView { AppDragView() }
    func updateNSView(_ view: AppDragView, context: Context) {}
}

final class AppDragView: NSView, NSDraggingSource {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    // Taken here, or the hosting view would keep the drag that follows.
    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
        let point = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(CGRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48), contents: NSApp.applicationIconImage)
        beginDraggingSession(with: [item], event: event, source: self).animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { [.copy, .generic, .link] }

    // The card can lie over the window: it lets the drop through.
    func draggingSession(_ session: NSDraggingSession, willBeginAt point: NSPoint) { window?.ignoresMouseEvents = true }
    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) { window?.ignoresMouseEvents = false }
}

#Preview {
    VStack {
        PermissionCardView(card: PermissionCard(list: .allFiles, offersSkip: true))
        PermissionCardView(card: PermissionCard(list: .calendars, offersSkip: false))
    }
    .padding()
}
