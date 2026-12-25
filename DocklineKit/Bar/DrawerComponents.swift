import SwiftUI

/// One page of a drawer, as its tab shows it.
nonisolated protocol DrawerPage: Hashable, CaseIterable, Identifiable where AllCases: RandomAccessCollection {
    var title: LocalizedStringResource { get }
    var symbol: String { get }
}

nonisolated extension DrawerPage {
    var id: Self { self }
}

/// Only the open page has its name: five would not fit.
struct DrawerTabs<Page: DrawerPage, Trailing: View>: View {
    @Binding var selection: Page
    var onSearch: (() -> Void)?
    @ViewBuilder let trailing: Trailing
    @Environment(DockDrawerPresentation.self) private var presentation: DockDrawerPresentation?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var plate

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Page.allCases) { page in
                let isOpen = page == selection
                Button { open(page) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: page.symbol).font(.system(size: 11.5, weight: .medium)).frame(width: 15)
                        if isOpen { Text(page.title).font(.system(size: 10.5, weight: .semibold)).fixedSize() }
                    }
                    .foregroundStyle(isOpen ? .primary : .secondary)
                    .padding(.leading, isOpen ? 6 : 0).padding(.trailing, isOpen ? 8 : 0)
                    // Five tabs beside their tools are tight: the closed ones give way.
                    .frame(minWidth: isOpen ? nil : 20, maxWidth: isOpen ? nil : 27).frame(height: 20)
                    .background {
                        if isOpen {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.primary.opacity(0.18))
                                .matchedGeometryEffect(id: reduceMotion ? AnyHashable(page) : AnyHashable("plate"), in: plate)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(page.title))
                .accessibilityAddTraits(isOpen ? .isSelected : [])
                .help(Text(page.title))
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) { trailing }
        }
        .onAppear {
            presentation?.onKey = { key in
                switch key {
                case .page(let offset):
                    let pages = Array(Page.allCases)
                    guard let index = pages.firstIndex(of: selection) else { return true }
                    // Past the last page comes the first.
                    open(pages[(index + offset + pages.count) % pages.count])
                    return true
                case .search:
                    onSearch?()
                    return onSearch != nil
                }
            }
        }
    }

    private func open(_ page: Page) { withAnimation(.smooth(duration: 0.25)) { selection = page } }
}

/// A small button beside the tabs.
struct DrawerTool: View {
    let symbol: String
    let title: LocalizedStringResource
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).frame(width: 22, height: 20).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .help(Text(title))
    }
}

/// A coloured dot, a name, and its figure under them.
struct LegendFigure: View {
    let color: Color
    /// In place of the dot.
    var symbol: String?
    let title: LocalizedStringResource
    let value: String
    var detail: String?
    var design = Font.Design.monospaced
    @Environment(\.dockScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol).dockFont(8, .bold).foregroundStyle(color)
                } else {
                    Circle().fill(color).frame(width: 5 * scale, height: 5 * scale)
                }
                Text(title).dockFont(9.5, .medium).foregroundStyle(.secondary)
            }
            Text(verbatim: value).font(.system(size: 11 * scale, weight: .semibold, design: design)).monospacedDigit()
            if let detail { Text(verbatim: detail).font(.system(size: 9 * scale, design: design)).monospacedDigit().foregroundStyle(.tertiary) }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A thin track with a coloured stretch, from `start` to `end` of its length.
struct RangeBar: View {
    var start = 0.0
    let end: Double
    let colors: [Color]
    var height: CGFloat = 3
    var hasTrack = true

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                if hasTrack { Capsule().fill(.primary.opacity(0.12)) }
                // The gradient spans the whole track, so a colour means the same value on every row.
                LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
                    .mask(alignment: .leading) {
                        Capsule().frame(width: max(height, width * (min(end, 1) - max(start, 0)))).offset(x: width * max(start, 0))
                    }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// What a widget says when it cannot show anything yet.
struct WidgetNotice: View {
    let symbol: String
    let text: LocalizedStringResource
    let isCompact: Bool
    @Environment(\.dockScale) private var scale

    var body: some View {
        HStack(spacing: 8 * scale) {
            Image(systemName: symbol).dockFont(17).foregroundStyle(.secondary)
            if !isCompact { Text(text).dockFont(12, .medium).foregroundStyle(.secondary).lineLimit(1) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(text))
        .help(Text(text))
    }
}

/// The same in a drawer, with the button that settles it.
public struct DrawerNotice<Action: View>: View {
    let symbol: String
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?
    @ViewBuilder let action: Action

    public init(symbol: String, title: LocalizedStringResource, detail: LocalizedStringResource? = nil, @ViewBuilder action: () -> Action) {
        (self.symbol, self.title, self.detail, self.action) = (symbol, title, detail, action())
    }

    public var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.system(size: 13, weight: .semibold))
            if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary) }
            action.buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small).padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }
}

extension View {
    /// A scroll view that fades at both ends. The upper fade lies over a margin of its own: at rest it hides nothing.
    func fadesAtEnds() -> some View {
        let margin: CGFloat = 4
        return contentMargins(.top, margin, for: .scrollContent).mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: margin)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
            }
        }
        .padding(.top, -margin)
    }
}
