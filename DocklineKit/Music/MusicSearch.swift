import SwiftUI

private nonisolated enum SearchScope: DrawerPage {
    case all, songs, artists, albums, playlists

    var title: LocalizedStringResource {
        switch self {
        case .all: "Tout"
        case .songs: "Titres"
        case .artists: "Artistes"
        case .albums: "Albums"
        case .playlists: "Playlists"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .songs: "music.note"
        case .artists: "person.fill"
        case .albums: "square.stack"
        case .playlists: "music.note.list"
        }
    }
}

/// The library's songs, artists, albums and playlists whose name holds the words typed above the drawer.
struct MusicSearch: View {
    let music: MusicPlayer
    let query: String
    let close: () -> Void
    @State private var scope = SearchScope.all
    @State private var found: MusicCatalog?

    var body: some View {
        let words = query.trimmingCharacters(in: .whitespaces)
        DrawerTabs(selection: $scope) { DrawerTool(symbol: "xmark", title: "Fermer la recherche", action: close) }
            .padding(.horizontal, DockWidgetMetrics.drawerPadding)
        LibraryPage(music: music) { catalog in
            ZStack {
                if words.isEmpty {
                    QuietNotice(symbol: "magnifyingglass", title: "Cherche titres, artistes, albums et playlists",
                                detail: "Dans la bibliothèque de ce Mac", symbolSize: 17) {}
                } else if let found {
                    if found == MusicCatalog() {
                        QuietNotice(symbol: "magnifyingglass", title: "Aucun résultat", symbolSize: 17) {}
                    } else {
                        CollectionBrowser(music: music) { open in results(found, open) }.id("\(scope)\(words)")
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Waits for a pause in the typing.
            .task(id: words) {
                guard !words.isEmpty else { return found = nil }
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                let read = await catalog.search(words)
                if !Task.isCancelled { found = read }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func results(_ found: MusicCatalog, _ open: @escaping (MusicCollection) -> Void) -> some View {
        MediaList {
            section(.songs, found.songs) { song in SongRow(song: song, library: music.library) { music.play(song) } }
            section(.artists, found.artists) { CollectionRow(collection: $0, library: music.library, open: open) }
            section(.albums, found.albums) { CollectionRow(collection: $0, library: music.library, open: open) }
            section(.playlists, found.playlists) { CollectionRow(collection: $0, library: music.library, open: open) }
        }
    }

    /// Three of each kind together, or every one of the kind chosen.
    @ViewBuilder private func section<Item: Identifiable>(_ kind: SearchScope, _ items: [Item], @ViewBuilder row: @escaping (Item) -> some View) -> some View {
        if scope == kind {
            ForEach(items, content: row)
        } else if scope == .all, !items.isEmpty {
            HStack {
                Text(kind.title)
                Spacer()
                if items.count > 3 {
                    Button("Tout voir") { withAnimation(.smooth(duration: 0.25)) { scope = kind } }.buttonStyle(.plain)
                }
            }
            .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            .padding(.leading, 12).padding(.trailing, 13).frame(height: 22)
            ForEach(items.prefix(3), content: row)
        }
    }
}
