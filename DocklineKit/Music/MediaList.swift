import Observation
import SwiftUI

/// The sizes shared by the lists of the music and weather drawers.
nonisolated enum MediaMetrics {
    /// From a list's row to the drawer's edge, and from the row's edge to its content.
    static let rowInset: CGFloat = 8
    static let rowPadding: CGFloat = 12
    static let rowHeight: CGFloat = 41
    static let coverSide: CGFloat = 28
    /// Under a list, where it has faded out.
    static let bottomInset: CGFloat = 8
}

/// Rows that fade at the bottom, with a thin bar that shows for a moment, then while they scroll.
struct MediaList<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var thumb = ScrollThumb()
    @State private var isScrolling = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) { content }.padding(.horizontal, MediaMetrics.rowInset).padding(.bottom, MediaMetrics.bottomInset)
        }
        .scrollIndicators(.never)
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 12)
            }
        }
        .overlay(alignment: .bottomTrailing) { ScrollThumbView(thumb: thumb, isScrolling: isScrolling) }
        .onScrollGeometryChange(for: ScrollThumb.Extent.self) { geometry in
            .init(offset: geometry.contentOffset.y, content: geometry.contentSize.height, container: geometry.containerSize.height)
        } action: { thumb.extent = $1 }
        .onScrollPhaseChange { isScrolling = $1.isScrolling }
    }
}

/// Apart from the list, so scrolling redraws the bar alone.
@Observable
private final class ScrollThumb {
    nonisolated struct Extent: Equatable, Sendable { var offset = 0.0, content = 0.0, container = 0.0 }
    var extent = Extent()
}

private struct ScrollThumbView: View {
    let thumb: ScrollThumb
    let isScrolling: Bool
    @State private var isShown = true

    var body: some View {
        let extent = thumb.extent, track = min(extent.container, 133)
        if extent.content > extent.container + 1 {
            let height = max(track * extent.container / extent.content, 24)
            let share = min(max(extent.offset / (extent.content - extent.container), 0), 1)
            Capsule().fill(.primary.opacity(0.4)).frame(width: 3, height: height)
                .offset(y: (track - height) * share)
                .frame(height: track, alignment: .top)
                .padding(.trailing, 2.5)
                .opacity(isShown ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .task(id: isScrolling) {
                    isShown = true
                    guard !isScrolling else { return }
                    do { try await Task.sleep(for: .seconds(0.8)) } catch { return }
                    withAnimation(.easeOut(duration: 0.25)) { isShown = false }
                }
        }
    }
}

/// A cover or a symbol, a title over a detail, and what goes at the end.
struct MediaRow<Cover: View, Detail: View, Trailing: View>: View {
    let title: String
    var isLit = false
    var height = MediaMetrics.rowHeight
    @ViewBuilder let cover: Cover
    @ViewBuilder let detail: Detail
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            cover.frame(width: MediaMetrics.coverSide, height: MediaMetrics.coverSide)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title).font(.system(size: 12, weight: .semibold))
                detail.font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, MediaMetrics.rowPadding)
        .frame(height: height)
        .background(.primary.opacity(isLit ? 0.1 : 0), in: .rect(cornerRadius: 6, style: .continuous))
        .contentShape(.rect)
    }
}

/// The faint plate under a symbol that stands for a picture.
struct MediaTile<Symbol: View>: View {
    @ViewBuilder let symbol: Symbol

    var body: some View {
        symbol.frame(width: MediaMetrics.coverSide, height: MediaMetrics.coverSide)
            .background(.primary.opacity(0.04), in: .rect(cornerRadius: 6, style: .continuous))
    }
}

/// What a page says when it has nothing to show: smaller and quieter than `DrawerNotice`.
struct QuietNotice<Action: View>: View {
    let symbol: String
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?
    var symbolSize: CGFloat = 15
    @ViewBuilder let action: Action

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: symbolSize)).foregroundStyle(.tertiary).frame(height: 10).accessibilityHidden(true)
                .padding(.bottom, symbolSize - 14)
            Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
            if let detail { Text(detail).font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary) }
            action.buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
