import CoreGraphics
import Foundation
import ImageIO
import iTunesLibrary
import Observation

/// Music's library through Apple's iTunesLibrary framework: free, without an account, and Music need not run. Read again
/// each time a page needs it; the lists and covers of the last reading stay, the framework's objects go with the drawer.
@Observable
final class MusicLibrary {
    enum State: Equatable { case idle, loading, loaded(MusicCatalog), unreadable }

    private(set) var state = State.idle
    @ObservationIgnored private var reader = LibraryReader()
    /// Being read, or read since the drawer opened.
    @ObservationIgnored private var isCurrent = false
    /// Each cover is a 56 pixel square, 12 KB.
    @ObservationIgnored private let covers: NSCache<NSNumber, CGImage> = {
        let cache = NSCache<NSNumber, CGImage>()
        cache.countLimit = 200
        return cache
    }()

    /// Whether macOS allows it, without reading the songs. The first call shows the prompt, as `load`.
    @concurrent static func isReadable() async -> Bool { (try? ITLibrary(apiVersion: "1.1")) != nil }

    /// The first call shows macOS's permission prompt, so it only ever follows a click on « Autoriser ».
    func load() async {
        guard !isCurrent else { return }
        isCurrent = true
        if !isLoaded { state = .loading }
        let reader = reader, catalog = await reader.read()
        // Closed meanwhile, and perhaps opened again with another reader.
        guard reader === self.reader else { return }
        isCurrent = catalog != nil
        let new = catalog.map(State.loaded) ?? .unreadable
        if state != new { state = new }
    }

    private var isLoaded: Bool { if case .loaded = state { true } else { false } }

    func close() {
        #if DEBUG
        if isSample { return }
        #endif
        if !isLoaded { state = .idle }
        isCurrent = false
        reader = LibraryReader()
    }

    func cachedCover(_ song: UInt64) -> CGImage? { covers.object(forKey: song as NSNumber) }

    func cover(_ song: UInt64) async -> CGImage? {
        if let cover = cachedCover(song) { return cover }
        guard let cover = await reader.cover(song) else { return nil }
        covers.setObject(cover, forKey: song as NSNumber)
        return cover
    }

    #if DEBUG
    @ObservationIgnored private var isSample = false
    func show(_ catalog: MusicCatalog, covers: [UInt64: CGImage]) {
        state = .loaded(catalog)
        isSample = true
        isCurrent = true
        for (song, cover) in covers { self.covers.setObject(cover, forKey: song as NSNumber) }
    }
    #endif
}

/// Holds the framework's objects, which may not leave it, off the main actor.
private actor LibraryReader {
    private var items: [UInt64: ITLibMediaItem] = [:]
    private var catalog: MusicCatalog?

    /// Nil when macOS refuses the library or Music has none.
    func read() -> MusicCatalog? {
        if let catalog { return catalog }
        guard let library = try? ITLibrary(apiVersion: "1.1") else { return nil }
        let songs = library.allMediaItems.filter { $0.mediaKind == .kindSong }
        items = Dictionary(songs.map { ($0.persistentID.uint64Value, $0) }) { first, _ in first }
        let entries = songs.map { item in
            MusicCatalog.Entry(song: Self.song(item), albumID: item.album.persistentID.uint64Value, albumArtist: item.album.albumArtist,
                               played: item.lastPlayedDate, added: item.addedDate, hasCover: item.hasArtworkAvailable,
                               disc: item.album.discNumber, number: item.trackNumber)
        }
        // Folders, and the lists Music makes of its own media, are not playlists for the owner; the favourites are.
        let playlists = library.allPlaylists.filter {
            $0.isVisible && !$0.isPrimary && [.regular, .smart, .genius].contains($0.kind) && [.kindNone, .kindLovedSongs].contains($0.distinguishedKind)
        }
        let catalog = MusicCatalog(playlists: playlists.map { playlist in
            let items = playlist.items.filter { $0.mediaKind == .kindSong }
            return MusicCollection(kind: .playlist, id: String(playlist.persistentID.uint64Value), title: playlist.name,
                                   detail: items.count == 1 ? String(localized: "1 titre") : String(localized: "\(items.count) titres"),
                                   cover: items.first(where: \.hasArtworkAvailable)?.persistentID.uint64Value, songs: items.map(Self.song))
        }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }, entries: entries)
        self.catalog = catalog
        return catalog
    }

    func cover(_ song: UInt64) -> CGImage? {
        // Scrolled past before its turn came.
        guard !Task.isCancelled else { return nil }
        // Its row may come from the last reading, before this one has begun.
        _ = read()
        guard let data = items[song]?.artwork?.imageData else { return nil }
        return MusicPlayer.thumbnail(data, side: Int(MediaMetrics.coverSide) * 2)
    }

    private static func song(_ item: ITLibMediaItem) -> MusicSong {
        MusicSong(id: item.persistentID.uint64Value, title: item.title, artist: item.artist?.name ?? "", album: item.album.title ?? "")
    }
}
