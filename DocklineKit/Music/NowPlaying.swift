import Foundation

/// The track a player announced, and where it stood at that moment.
public nonisolated struct NowPlaying: Equatable, Sendable {
    public let app: PlayerApp
    public internal(set) var title: String
    public internal(set) var artist: String
    var album: String
    /// Seconds; 0 for a live stream.
    public internal(set) var duration: Double
    public internal(set) var isPlaying: Bool
    var position: Double
    /// When `position` was true.
    var date: Date

    /// Carried on from the last known position, so nothing has to ask the player again.
    public func position(at date: Date) -> Double {
        let elapsed = isPlaying ? max(0, date.timeIntervalSince(self.date)) : 0
        let position = max(0, position + elapsed)
        return duration > 0 ? min(position, duration) : position
    }

    /// Neither player gives an identifier in its notification.
    var identity: [String] { [app.rawValue, title, artist, album] }
    func isSameTrack(as other: NowPlaying?) -> Bool { identity == other?.identity }

    /// Reads the notification of either player; nil when it stopped.
    init?(app: PlayerApp, info: [AnyHashable: Any], date: Date) {
        let state = (info["Player State"] as? String)?.lowercased()
        guard state == "playing" || state == "paused", let title = info["Name"] as? String else { return nil }
        self.init(app: app, title: title, artist: info["Artist"] as? String ?? "", album: info["Album"] as? String ?? "",
                  duration: ((info["Total Time"] ?? info["Duration"]) as? NSNumber).map { $0.doubleValue / 1000 } ?? 0,
                  isPlaying: state == "playing", position: (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0, date: date)
    }

    init(app: PlayerApp, title: String, artist: String, album: String, duration: Double, isPlaying: Bool, position: Double, date: Date) {
        self.app = app
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.isPlaying = isPlaying
        self.position = position
        self.date = date
    }

    /// « 3:07 », « 1:02:45 ».
    static func clock(_ seconds: Double) -> String {
        let seconds = Int(max(0, seconds))
        let tail = String(format: "%02d", seconds % 60)
        return seconds < 3600 ? "\(seconds / 60):\(tail)" : "\(seconds / 3600):\(String(format: "%02d", seconds / 60 % 60)):\(tail)"
    }
}
