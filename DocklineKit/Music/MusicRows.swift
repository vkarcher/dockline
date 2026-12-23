import SwiftUI

extension MusicCollection.Kind {
    /// Stands for a missing cover.
    var symbol: String {
        switch self {
        case .playlist: "music.note.list"
        case .artist: "person.fill"
        case .album: "square.stack"
        }
    }
}

struct SongRow: View {
    let song: MusicSong
    let library: MusicLibrary
    let play: () -> Void

    var body: some View {
        MediaButton(title: song.title, detail: song.subtitle) { SongCover(song: song.id, library: library) } action: { play() }
    }
}

struct CollectionRow: View {
    let collection: MusicCollection
    let library: MusicLibrary
    let open: (MusicCollection) -> Void

    var body: some View {
        MediaButton(title: collection.title, detail: collection.detail) {
            SongCover(song: collection.cover, library: library, symbol: collection.kind.symbol, isRound: collection.kind == .artist)
        } action: { open(collection) }
    }
}

/// A row that lights up under the pointer.
struct MediaButton<Cover: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let cover: Cover
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            MediaRow(title: title, isLit: isHovered, height: detail.isEmpty ? MediaMetrics.rowHeight - 1 : MediaMetrics.rowHeight) { cover } detail: {
                if !detail.isEmpty { Text(verbatim: detail) }
            } trailing: {}
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// A song's cover from the library, read when its row comes on screen. A plain plate stands there meanwhile.
struct SongCover: View {
    let song: UInt64?
    let library: MusicLibrary
    var symbol = "music.note"
    var isRound = false
    var side = MediaMetrics.coverSide
    @State private var cover: CGImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            Rectangle().fill(.primary.opacity(0.04))
            if let cover = cover ?? song.flatMap(library.cachedCover) {
                Image(decorative: cover, scale: 2).resizable().scaledToFill()
            } else if song == nil || isMissing {
                Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(.tertiary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: isRound ? side / 2 : 5, style: .continuous))
        .accessibilityHidden(true)
        .task(id: song) {
            guard let song else { return }
            let read = await library.cover(song)
            if !Task.isCancelled { (cover, isMissing) = (read, read == nil) }
        }
    }
}

/// What a list cannot say, under its last row.
struct ListFootnote: View {
    private let text: LocalizedStringResource
    init(_ text: LocalizedStringResource) { self.text = text }

    var body: some View { Text(text).font(.system(size: 9)).foregroundStyle(.tertiary).padding(.vertical, 6) }
}
