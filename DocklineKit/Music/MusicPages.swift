import SwiftUI

/// Asks before the first reading of the library, then reads it and hands it over.
struct LibraryPage<Content: View>: View {
    let music: MusicPlayer
    @ViewBuilder let content: (MusicCatalog) -> Content

    var body: some View {
        page
            // What the last opening read shows meanwhile.
            .task(id: music.readsLibrary && music.library.state == .idle) { if music.readsLibrary { await music.library.load() } }
    }

    @ViewBuilder private var page: some View {
        if !music.readsLibrary {
            QuietNotice(symbol: "music.note.list", title: "Tes playlists, tes artistes et tes écoutes, lus sur ce Mac seulement") {
                Button("Autoriser l’accès…") { music.readsLibrary = true }
            }
        } else {
            switch music.library.state {
            case .loaded(let catalog): content(catalog)
            case .unreadable:
                QuietNotice(symbol: "lock", title: "Bibliothèque illisible", detail: "Autorise \(HostApp.name) dans Médias et Apple Music.") {
                    Button("Ouvrir Réglages Système…") { PrivacySettings.mediaLibrary.open() }
                }
            case .idle, .loading:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct UpNextPage: View {
    let music: MusicPlayer

    var body: some View {
        ZStack {
            if let track = music.track, track.app == .spotify {
                QuietNotice(symbol: "list.bullet", title: "Spotify ne donne pas sa file d’attente") {}
            } else if music.track == nil || music.queue == [] {
                QuietNotice(symbol: "list.bullet", title: "Aucun titre à venir", detail: "Clique sur la loupe pour lancer un morceau") {}
            } else if let queue = music.queue {
                QueueList(tracks: queue)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Nothing announces a song added by hand.
        .onAppear(perform: music.readQueue)
    }
}

struct QueueList: View {
    let tracks: [QueuedTrack]

    var body: some View {
        MediaList {
            ForEach(tracks) { track in
                MediaButton(title: track.title, detail: track.artist) { QueueCover(data: track.cover) } action: { Task { await MusicQueue.play(track) } }
            }
        }
    }
}

private struct QueueCover: View {
    let data: Data?

    var body: some View {
        ZStack {
            Rectangle().fill(.primary.opacity(0.04))
            if let image = data.flatMap(NSImage.init(data:)) { Image(nsImage: image).resizable().scaledToFill() }
        }
        .clipShape(.rect(cornerRadius: 5, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A list of collections, and the page of the one opened in it.
struct CollectionBrowser<List: View>: View {
    let music: MusicPlayer
    @ViewBuilder let list: (@escaping (MusicCollection) -> Void) -> List
    @State private var opened: MusicCollection?

    var body: some View {
        ZStack {
            if let opened {
                CollectionPage(collection: opened, music: music) { show(nil) }.transition(.opacity)
            } else {
                list { collection in
                    // A single is its only song.
                    if collection.kind != .playlist, collection.songs.count == 1 { music.play(collection.songs[0]) } else { show(collection) }
                }
                .transition(.opacity)
            }
        }
    }

    private func show(_ collection: MusicCollection?) { withAnimation(.smooth(duration: 0.25)) { opened = collection } }
}

struct CollectionList: View {
    let collections: [MusicCollection]
    let library: MusicLibrary
    let none: LocalizedStringResource
    let open: (MusicCollection) -> Void

    var body: some View {
        if collections.isEmpty {
            QuietNotice(symbol: "music.note.list", title: none) {}
        } else {
            MediaList { ForEach(collections) { CollectionRow(collection: $0, library: library, open: open) } }
        }
    }
}

private struct CollectionPage: View {
    let collection: MusicCollection
    let music: MusicPlayer
    let close: () -> Void

    var body: some View {
        let playlist = collection.kind == .playlist ? collection : nil
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button(action: close) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        .frame(width: 13, height: 24, alignment: .leading).contentShape(.rect)
                }
                .accessibilityLabel(Text("Retour"))
                SongCover(song: collection.cover, library: music.library, symbol: collection.kind.symbol, isRound: collection.kind == .artist, side: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: collection.title).font(.system(size: 12, weight: .semibold))
                    if !collection.detail.isEmpty { Text(verbatim: collection.detail).font(.system(size: 10)).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                // Music plays a playlist as a whole, not an artist nor an album.
                if let playlist {
                    Button { music.play(nil, in: playlist) } label: {
                        Image(systemName: "play.circle.fill").font(.system(size: 22)).foregroundStyle(.primary.opacity(0.85))
                    }
                    .accessibilityLabel(Text("Lire \(playlist.title)"))
                }
            }
            .buttonStyle(.plain)
            .padding(.leading, 20).padding(.trailing, 21).frame(height: 33)
            MediaList {
                // A playlist may hold the same song twice.
                ForEach(Array(collection.songs.enumerated()), id: \.offset) { _, song in
                    SongRow(song: song, library: music.library) { music.play(song, in: playlist) }
                }
            }
        }
    }
}
