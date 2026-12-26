import SwiftUI

/// What the room beside the Dock did to a widget the owner moved or enlarged.
nonisolated enum RoomNotice: Equatable {
    case compact(DockSide), refused(DockSide)

    var text: LocalizedStringResource {
        switch self {
        case .compact(.left): "Pas assez de place à gauche : il passe en compact."
        case .compact(.right): "Pas assez de place à droite : il passe en compact."
        case .refused(.left): "Pas de place à gauche."
        case .refused(.right): "Pas de place à droite."
        }
    }
}

nonisolated extension RoomNotice? {
    var isRefusal: Bool { if case .refused = self { true } else { false } }
}

/// A few words on glass over the stage, as the Dock's own labels.
struct StageLabel: View {
    let text: LocalizedStringResource

    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
            .padding(.horizontal, 12).frame(height: 26)
            .glassEffect(.regular, in: .capsule)
            .allowsHitTesting(false)
    }
}

#Preview {
    VStack { StageLabel(text: "Supprimer"); StageLabel(text: RoomNotice.compact(.right).text) }.padding().background(.indigo)
}
