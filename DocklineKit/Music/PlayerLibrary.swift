import AppKit

nonisolated enum RepeatMode: String, Sendable {
    case off = "kRpO", all = "kAll", one = "kRp1"
    var next: RepeatMode { self == .off ? .all : self == .all ? .one : .off }
}

/// The songs and the modes of Music, through the Apple Events it documents in its dictionary. Spotify's
/// dictionary has none of this.
nonisolated extension PlayerApp {
    /// A playlist from its start or from one of its songs, else the song alone in the library.
    @concurrent func play(_ song: MusicSong?, in playlist: MusicCollection?) async {
        guard self == .music else { return }
        // Any « playlist »: those of Apple Music are not « user playlists ».
        let list = playlist.flatMap { UInt64($0.id) }.map { NSAppleEventDescriptor.first("cPly", persistentID: $0) } ?? .element("cLiP", at: 1, of: .null())
        play(song.map { .first("cTrk", persistentID: $0.id, of: list) } ?? list)
    }

    private func play(_ object: NSAppleEventDescriptor) {
        let event = event(fourCC("hook"), fourCC("Play"))
        event.setParam(object, forKeyword: keyDirectObject)
        _ = send(event)
    }

    /// Starts the player behind the other apps when it is closed. Only from a click.
    @concurrent func launch() async -> Bool {
        if isRunning { return true }
        guard let url else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        guard (try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)) != nil else { return false }
        // It answers events a moment after it has launched.
        for _ in 0..<40 {
            if await permission() != .notRunning { return true }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return false }
        }
        return false
    }

    /// Nil where the player does not say: Spotify, or a station.
    @concurrent func isFavorite() async -> Bool? { self == .music ? get(Self.favorite)?.booleanValue : nil }
    /// Aims at the current track, so it checks first that the next one has not started.
    @concurrent func setFavorite(_ on: Bool, ifPlaying title: String) async {
        guard get(.property("pnam", of: .property("pTrk")))?.stringValue == title else { return }
        set(Self.favorite, to: .init(boolean: on))
    }

    @concurrent func isShuffling() async -> Bool? { self == .music ? get(.property("pShE"))?.booleanValue : nil }
    @concurrent func setShuffling(_ on: Bool) async { set(.property("pShE"), to: .init(boolean: on)) }

    @concurrent func repeatMode() async -> RepeatMode? {
        guard self == .music, let code = get(.property("pRpt"))?.enumCodeValue else { return nil }
        return [.off, .all, .one].first { fourCC($0.rawValue) == code }
    }
    @concurrent func setRepeatMode(_ mode: RepeatMode) async { set(.property("pRpt"), to: .init(enumCode: fourCC(mode.rawValue))) }

    /// The words saved in the track itself, if any.
    @concurrent func savedLyrics() async -> String? {
        guard self == .music, let text = get(.property("pLyr", of: .property("pTrk")))?.stringValue, !text.isEmpty else { return nil }
        return text
    }

    private static var favorite: NSAppleEventDescriptor { .property("pLov", of: .property("pTrk")) }
}

nonisolated extension NSAppleEventDescriptor {
    /// « first track of … whose persistent ID is "…" »: sixteen hexadecimal digits, as Music writes them.
    static func first(_ code: String, persistentID id: UInt64, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        // The property of the object being examined.
        let examined = NSAppleEventDescriptor(descriptorType: fourCC("exmn"), data: nil) ?? .null()
        let test = NSAppleEventDescriptor.record()
        test.setDescriptor(.property("pPIS", of: examined), forKeyword: fourCC("obj1"))
        test.setDescriptor(.init(enumCode: fourCC("=   ")), forKeyword: fourCC("relo"))
        test.setDescriptor(.init(string: persistentID(id)), forKeyword: fourCC("obj2"))
        let matches = object(code, form: "test", key: test.coerce(toDescriptorType: fourCC("cmpd")) ?? test, of: container)
        return element(code, at: 1, of: matches)
    }

    static func persistentID(_ id: UInt64) -> String {
        let digits = String(id, radix: 16, uppercase: true)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }
}
