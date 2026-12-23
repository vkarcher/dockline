import Foundation

nonisolated struct MusicSong: Identifiable, Equatable, Sendable {
    /// The persistent identifier, the same in the library's file and in Music itself.
    let id: UInt64
    let title: String
    let artist: String
    let album: String
    var subtitle: String { Self.subtitle(artist, album) }

    static func subtitle(_ artist: String, _ album: String) -> String { [artist, album].filter { !$0.isEmpty }.joined(separator: " - ") }
}

/// A playlist, an artist or an album, with its songs.
nonisolated struct MusicCollection: Identifiable, Equatable, Sendable {
    enum Kind: Sendable { case playlist, artist, album }

    let kind: Kind
    /// A playlist's and an album's persistent identifier, an artist's name.
    let id: String
    let title: String
    var detail = ""
    /// The song whose cover stands for all of them.
    let cover: UInt64?
    let songs: [MusicSong]
}

/// Music's library as the drawer shows it, read once per opening.
nonisolated struct MusicCatalog: Equatable, Sendable {
    /// One song as the library's file describes it.
    struct Entry {
        let song: MusicSong
        let albumID: UInt64
        var albumArtist: String?
        var played, added: Date?
        var hasCover = false
        /// Its place in its album.
        var disc = 0, number = 0
    }

    var songs: [MusicSong] = []
    var playlists: [MusicCollection] = []
    /// The one heard last first, then the others by name.
    var artists: [MusicCollection] = []
    /// The one added last first, then the others by name.
    var albums: [MusicCollection] = []
    var recents: [MusicSong] = []
    /// The first of `albums`, those with a date.
    var added: [MusicCollection] = []
    static let longestList = 50

    init(playlists: [MusicCollection] = [], entries: [Entry] = []) {
        self.playlists = playlists
        songs = entries.map(\.song).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        recents = entries.filter { $0.played != nil }.sorted { ($0.played ?? .distantPast) > ($1.played ?? .distantPast) }
            .prefix(Self.longestList).map(\.song)

        let names = Set(entries.map(\.song.artist))
        artists = Self.grouped(entries, by: { Self.leadArtist($0.song.artist, among: names) }, date: \.played).compactMap { name, _, entries in
            name.isEmpty ? nil : MusicCollection(kind: .artist, id: name, title: name, cover: Self.cover(of: entries), songs: entries.map(\.song))
        }
        let dated = Self.grouped(entries, by: \.albumID, date: \.added).map { id, date, entries in
            let entries = entries.sorted { ($0.disc, $0.number) < ($1.disc, $1.number) }, title = entries[0].song.album
            return (date: date, album: MusicCollection(
                kind: .album, id: String(id), title: title.isEmpty ? String(localized: "Album inconnu") : title,
                detail: title.isEmpty ? "" : entries[0].albumArtist ?? entries[0].song.artist, cover: Self.cover(of: entries), songs: entries.map(\.song)))
        }
        albums = dated.map(\.album)
        added = dated.prefix { $0.date != nil }.prefix(Self.longestList).map(\.album)
    }

    /// The groups with the latest date first, then those without one, by name.
    private static func grouped<Key: Hashable>(_ entries: [Entry], by key: (Entry) -> Key,
                                               date: (Entry) -> Date?) -> [(key: Key, date: Date?, entries: [Entry])] {
        Dictionary(grouping: entries, by: key).map { ($0.key, $0.value.compactMap(date).max(), $0.value) }.sorted { one, other in
            if one.1 != other.1 { return (one.1 ?? .distantPast) > (other.1 ?? .distantPast) }
            return one.2[0].song.subtitle.localizedStandardCompare(other.2[0].song.subtitle) == .orderedAscending
        }
    }

    private static func cover(of entries: [Entry]) -> UInt64? { entries.first(where: \.hasCover)?.song.id }

    /// « Nora, Milo & X » counts as Nora, but only when Nora also has songs alone: « Oak, Pine & Ash » stays whole.
    static func leadArtist(_ name: String, among names: Set<String>) -> String {
        guard let end = [", ", " & "].compactMap({ name.range(of: $0)?.lowerBound }).min() else { return name }
        let lead = String(name[..<end])
        return names.contains(lead) ? lead : name
    }

    /// What contains the words typed, in the names only. Off the main actor: a large library takes a few dozen milliseconds.
    @concurrent func search(_ query: String) async -> MusicCatalog {
        func matches(_ text: String) -> Bool { text.localizedStandardContains(query) }
        var found = MusicCatalog()
        found.songs = songs.filter { matches($0.title) || matches($0.artist) }
        found.artists = artists.filter { matches($0.title) }
        found.albums = albums.filter { matches($0.title) }
        found.playlists = playlists.filter { matches($0.title) }
        return found
    }
}
