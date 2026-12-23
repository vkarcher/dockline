import SwiftUI

public struct ReorderButtons<Item: Identifiable>: View {
    @Binding var items: [Item]
    private let id: Item.ID

    public init(items: Binding<[Item]>, id: Item.ID) {
        _items = items
        self.id = id
    }

    public var body: some View {
        ControlGroup {
            move(by: -1, "chevron.up", "Monter")
            move(by: 1, "chevron.down", "Descendre")
        }
        .fixedSize()
    }

    private func move(by offset: Int, _ symbol: String, _ title: LocalizedStringKey) -> some View {
        let index = items.firstIndex { $0.id == id } ?? 0
        return Button(title, systemImage: symbol) { items.swapAt(index, index + offset) }
            .labelStyle(.iconOnly).disabled(!items.indices.contains(index + offset))
    }
}

/// A granted access, shown rather than offered.
public struct GrantedStatus: View {
    public init() {}

    public var body: some View {
        Label("Autorisé", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
    }
}
