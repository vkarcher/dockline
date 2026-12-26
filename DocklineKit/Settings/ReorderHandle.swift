import SwiftUI

/// Rows dragged by their handle change places as the pointer passes them.
public struct ReorderHandle<Item: Identifiable>: View {
    @Binding var items: [Item]
    private let id: Item.ID
    private let rowHeight: CGFloat
    /// How far the row has already moved under the pointer.
    @State private var travelled: CGFloat = 0

    public init(items: Binding<[Item]>, id: Item.ID, rowHeight: CGFloat) {
        _items = items
        (self.id, self.rowHeight) = (id, rowHeight)
    }

    public var body: some View {
        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
            .frame(width: 28, height: 28).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { drag in
                let steps = Int(((drag.translation.height - travelled) / rowHeight).rounded())
                if steps != 0 { travelled += CGFloat(move(by: steps)) * rowHeight }
            }.onEnded { _ in travelled = 0 })
            .accessibilityElement().accessibilityLabel(Text("Ordre"))
            .accessibilityAction(named: Text("Monter")) { move(by: -1) }
            .accessibilityAction(named: Text("Descendre")) { move(by: 1) }
            .contextMenu {
                Button("Monter") { move(by: -1) }
                Button("Descendre") { move(by: 1) }
            }
    }

    /// The rows really passed: fewer than asked at either end.
    @discardableResult private func move(by offset: Int) -> Int {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return 0 }
        let target = min(max(index + offset, 0), items.count - 1)
        guard target != index else { return 0 }
        var moved = items
        moved.insert(moved.remove(at: index), at: target)
        withAnimation(.snappy(duration: 0.2)) { items = moved }
        return target - index
    }
}
