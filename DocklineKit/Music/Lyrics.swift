import Foundation
import Observation

/// The words of a track, line by line in time when somebody timed them.
nonisolated enum Lyrics: Equatable, Sendable {
    struct Line: Equatable, Sendable, Identifiable {
        let time: Double
        let text: String
        var id: Double { time }
    }

    case synced([Line])
    case plain(String)
    case instrumental

    /// Reads the LRC format: « [01:23.45] words », several times before a line sung several times.
    static func lines(_ text: String) -> [Line] {
        var lines: [Double: String] = [:]
        for row in text.split(whereSeparator: \.isNewline) {
            var rest = row[...], times: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let parts = rest[rest.index(after: rest.startIndex)..<end].split(separator: ":")
                // « [ar:Artist] » and its like carry no time.
                guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) else { break }
                times.append(minutes * 60 + seconds)
                rest = rest[rest.index(after: end)...].drop { $0 == " " }
            }
            for time in times { lines[time] = rest.trimmingCharacters(in: .whitespaces) }
        }
        return lines.sorted { $0.key < $1.key }.map { Line(time: $0.key, text: $0.value) }
    }

    /// The line being sung, nil before the first.
    static func index(at position: Double, in lines: [Line]) -> Int? { lines.lastIndex { $0.time <= position } }

    /// Reads an answer of LRCLIB's `/api/get`.
    static func parse(_ data: Data) -> Lyrics? {
        struct Record: Decodable {
            let instrumental: Bool?
            let plainLyrics, syncedLyrics: String?
        }
        guard let record = try? JSONDecoder().decode(Record.self, from: data) else { return nil }
        if record.instrumental == true { return .instrumental }
        let lines = lines(record.syncedLyrics ?? "")
        if !lines.isEmpty { return .synced(lines) }
        return record.plainLyrics.flatMap { $0.isEmpty ? nil : .plain($0) }
    }
}

/// The words of the current track, looked up only while the lyrics page is on screen. LRCLIB (lrclib.net) is free, needs
/// no key and learns the title, the artist, the album and the length, nothing else.
@Observable
final class LyricsReader {
    enum State: Equatable { case loading, found(Lyrics), none, unreachable }

    private(set) var state = State.loading
    /// The last track read, so a page opened twice asks once.
    @ObservationIgnored private var read: NowPlaying?

    func load(_ track: NowPlaying) async {
        if track.isSameTrack(as: read) { return }
        state = .loading
        read = nil
        if await track.app.permission() == .granted, let words = await track.app.savedLyrics() {
            finish(.found(.plain(words.replacing("\r", with: "\n"))), of: track)
            return
        }
        guard !Task.isCancelled else { return }
        switch await Self.fetch(track) {
        case .success(let lyrics): finish(lyrics.map(State.found) ?? .none, of: track)
        // Not remembered: opening the page again tries again.
        case .failure: if !Task.isCancelled { state = .unreachable }
        }
    }

    #if DEBUG
    func show(_ lyrics: Lyrics, of track: NowPlaying) { finish(.found(lyrics), of: track) }
    #endif

    private func finish(_ state: State, of track: NowPlaying) {
        guard !Task.isCancelled else { return }
        self.state = state
        read = track
    }

    static func request(_ track: NowPlaying) -> URLRequest? {
        guard !track.title.isEmpty, !track.artist.isEmpty, var url = URL(string: "https://lrclib.net/api/get") else { return nil }
        var items = [URLQueryItem(name: "track_name", value: track.title), URLQueryItem(name: "artist_name", value: track.artist)]
        if !track.album.isEmpty { items.append(URLQueryItem(name: "album_name", value: track.album)) }
        // The only lengths the service accepts.
        if (1...3600).contains(track.duration.rounded()) { items.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))) }
        url.append(queryItems: items)
        var request = URLRequest(url: url, timeoutInterval: 15)
        // Asked by the service; generic, so it says nothing of the owner.
        request.setValue("mac-lyrics-widget/1.0", forHTTPHeaderField: "User-Agent")
        return request
    }

    private struct Unreachable: Error {}

    /// Success without lyrics means the service does not know the track.
    @concurrent private nonisolated static func fetch(_ track: NowPlaying) async -> Result<Lyrics?, Unreachable> {
        guard let request = await request(track) else { return .success(nil) }
        // Ephemeral: no cookie and no cache on disk.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request) else { return .failure(Unreachable()) }
        return switch (response as? HTTPURLResponse)?.statusCode {
        case 200: .success(Lyrics.parse(data))
        case 404: .success(nil)
        default: .failure(Unreachable())
        }
    }
}
