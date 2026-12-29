import AppKit
import ImageIO
import Observation

/// Follows Music and Spotify through the notifications they post themselves; nothing is polled.
@Observable
public final class MusicPlayer: NSObject {
    public private(set) var track: NowPlaying?
    /// The cover before stays until the new one comes.
    /// For the widget, which shows it at 48 pt at most.
    public private(set) var artwork: CGImage? { didSet { if artwork == nil { largeArtwork = nil } } }
    /// For what draws it larger; a big image reduced to the widget's size would shimmer there.
    public private(set) var largeArtwork: CGImage?
    @ObservationIgnored private var isArtworkCurrent = false
    /// Without it the title still shows; the cover, the position and the buttons need it.
    private(set) var permission = PlayerApp.Permission.notRunning
    /// Nil where the player does not say, which hides the button.
    private(set) var isFavorite: Bool?
    private(set) var isShuffling: Bool?
    private(set) var repeatMode: RepeatMode?
    /// Read at each track, before anybody asks: the drawer opens with its covers.
    private(set) var queue: [QueuedTrack]?
    /// The owner refused the permission to drive the player he has just clicked for.
    var isCommandRefused = false
    let lyrics = LyricsReader()
    let library = MusicLibrary()
    /// Off until the owner says so: the title of each track then goes to LRCLIB.
    var fetchesLyrics = UserDefaults.standard.bool(forKey: lyricsKey) { didSet { store(fetchesLyrics, Self.lyricsKey) } }
    /// Off until the owner says so: the first reading of Music's library shows macOS's permission prompt.
    var readsLibrary = UserDefaults.standard.bool(forKey: libraryKey) { didSet { store(readsLibrary, Self.libraryKey) } }
    private static let lyricsKey = "dockWidgets.music.lyrics", libraryKey = "dockWidgets.music.library"
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var details: Task<Void, Never>?
    @ObservationIgnored private var queueReading: Task<Void, Never>?

    private func store(_ consent: Bool, _ key: String) {
        #if DEBUG
        if isSample { return }
        #endif
        UserDefaults.standard.set(consent, forKey: key)
    }

    #if DEBUG
    func show(_ track: NowPlaying, artwork: CGImage?) {
        self.track = track
        (self.artwork, largeArtwork) = (artwork, artwork)
        permission = .granted
        isFavorite = true
        isShuffling = false
        repeatMode = .off
        isSample = true
        (fetchesLyrics, readsLibrary) = (true, true)
    }
    func showNothing() { (track, artwork) = (nil, nil) }
    @ObservationIgnored private var isSample = false
    #endif

    func start() {
        guard !isStarted else { return }
        isStarted = true
        for app in PlayerApp.allCases {
            // Delivered at once: by default macOS holds them back while the app is not active, which is always.
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(playerChanged), name: app.notification,
                                                                object: nil, suspensionBehavior: .deliverImmediately)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appTerminated),
                                                          name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appLaunched),
                                                          name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        details = Task { [weak self] in await self?.readRunningPlayer() }
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        details?.cancel()
        details = nil
        forgetQueue()
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        track = nil
        artwork = nil
    }

    /// With nothing loaded, play starts the player that is open, or else Music.
    public func send(_ command: PlayerApp.Command) {
        let app = track?.app ?? PlayerApp.allCases.first(where: \.isRunning) ?? .music
        guard command == .playPause || app.isRunning else { return }
        drive(app) { await app.send(command) }
    }

    func play(_ song: MusicSong?, in playlist: MusicCollection? = nil) {
        // Spotify would go on underneath, out of the widget's reach.
        let other = track.flatMap { $0.app != .music && $0.isPlaying ? $0.app : nil }
        drive(.music) {
            await other?.send(.playPause)
            await PlayerApp.music.play(song, in: playlist)
        }
    }

    /// Runs what the owner clicked for, once the player is open and he allows it: macOS asks here, the first time only.
    private func drive(_ app: PlayerApp, _ action: @escaping () async -> Void) {
        Task {
            guard await app.launch() else { return }
            let answer = await app.permission(asking: true)
            isCommandRefused = answer == .denied
            if track == nil || track?.app == app { permission = answer }
            if answer == .granted { await action() }
        }
    }

    func seek(to position: Double) {
        guard let app = track?.app else { return }
        track?.position = position
        track?.date = .now
        Task { await app.seek(to: position) }
    }

    /// Read while the drawer is open: nothing announces a favourite or the shuffle changed in Music itself.
    func readControls() async {
        #if DEBUG
        if isSample { return }
        #endif
        guard let track, permission == .granted else { return }
        let favorite = await track.app.isFavorite(), shuffling = await track.app.isShuffling(), mode = await track.app.repeatMode()
        guard !Task.isCancelled, track.isSameTrack(as: self.track) else { return }
        isFavorite = favorite
        isShuffling = shuffling
        repeatMode = mode
    }

    func toggleFavorite() {
        guard let track, let isFavorite else { return }
        self.isFavorite = !isFavorite
        Task { await track.app.setFavorite(!isFavorite, ifPlaying: track.title) }
    }

    func toggleShuffle() {
        guard let app = track?.app, let isShuffling else { return }
        self.isShuffling = !isShuffling
        Task { await app.setShuffling(!isShuffling) }
    }

    func advanceRepeatMode() {
        guard let app = track?.app, let mode = repeatMode?.next else { return }
        repeatMode = mode
        Task { await app.setRepeatMode(mode) }
    }

    /// Titles first, with the covers already known, then the covers that are missing.
    func readQueue() {
        #if DEBUG
        if isSample { return }
        #endif
        queueReading?.cancel()
        guard let track, track.app == .music else { return forgetQueue() }
        queueReading = Task { [weak self] in
            for covers in [false, true] {
                let read = await MusicQueue.read(covers: covers) ?? []
                guard let self, !Task.isCancelled else { return }
                let queue = MusicQueue.following(track, in: read, known: queue ?? [])
                if self.queue != queue { self.queue = queue }
                if queue.allSatisfy({ $0.cover != nil }) { return }
            }
        }
    }

    private func forgetQueue() {
        queueReading?.cancel()
        queue = nil
    }

    /// Only from the « Autoriser » button.
    func requestPermission() {
        guard let app = track?.app ?? PlayerApp.allCases.first(where: \.isRunning) else { return }
        // Not `details`: a track that changes behind the prompt would throw the answer away.
        Task { [weak self] in
            let answer = await app.permission(asking: true)
            guard let self, (track?.app ?? app) == app else { return }
            permission = answer
            // Refused: the other player must not take the place of this one.
            guard answer == .granted, isStarted else { return }
            details?.cancel()
            details = Task {
                if let track = self.track { await self.readDetails(of: track, artworkToo: true) } else { await self.readRunningPlayer() }
            }
        }
    }

    // MARK: - Events

    @objc private nonisolated func playerChanged(_ notification: Notification) {
        guard let app = PlayerApp.allCases.first(where: { $0.notification == notification.name }) else { return }
        let track = NowPlaying(app: app, info: notification.userInfo ?? [:], date: .now)
        // AppKit delivers distributed notifications on the main thread.
        MainActor.assumeIsolated { receive(track, from: app) }
    }

    @objc private nonisolated func appLaunched(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard app?.bundleIdentifier.flatMap(PlayerApp.init(rawValue:)) != nil else { return }
        MainActor.assumeIsolated {
            guard track == nil else { return }
            details?.cancel()
            details = Task { [weak self] in await self?.readRunningPlayer() }
        }
    }

    @objc private nonisolated func appTerminated(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard let player = app?.bundleIdentifier.flatMap(PlayerApp.init(rawValue:)) else { return }
        MainActor.assumeIsolated { receive(nil, from: player) }
    }

    private func receive(_ new: NowPlaying?, from app: PlayerApp) {
        guard let new else {
            // The other player may still be the one on screen.
            guard track?.app == app else { return }
            details?.cancel()
            forgetQueue()
            track = nil
            artwork = nil
            isShuffling = nil
            repeatMode = nil
            return
        }
        // A paused player that wakes up does not take the place of the one playing.
        if let track, track.app != app, track.isPlaying, !new.isPlaying { return }
        let isSameTrack = new.isSameTrack(as: track)
        var next = new
        // Music does not say where it stands: the last known position holds until it answers.
        if app == .music, isSameTrack, let track { next.position = track.position(at: .now) }
        // The other player's own would be shown, then sent to this one by a click.
        if track?.app != app { (isShuffling, repeatMode) = (nil, nil) }
        track = next
        if !isSameTrack {
            isArtworkCurrent = false
            isFavorite = nil
            readQueue()
        }
        details?.cancel()
        details = Task { [weak self] in await self?.readDetails(of: next, artworkToo: self?.isArtworkCurrent == false) }
    }

    /// The player that is playing, else the first one with a track.
    private func readRunningPlayer() async {
        var found: NowPlaying?, best = PlayerApp.Permission.notRunning
        for app in PlayerApp.allCases where app.isRunning {
            let permission = await app.permission()
            guard isStarted, !Task.isCancelled else { return }
            if best != .granted { best = permission }
            guard permission == .granted, let current = await app.nowPlaying(), isStarted, !Task.isCancelled else { continue }
            if found == nil || current.isPlaying { found = current }
            if current.isPlaying { break }
        }
        guard isStarted, !Task.isCancelled else { return }
        permission = best
        guard let found else { return }
        track = found
        readQueue()
        await readDetails(of: found, artworkToo: true)
    }

    private func readDetails(of track: NowPlaying, artworkToo: Bool) async {
        let answer = await track.app.permission()
        guard !Task.isCancelled else { return }
        permission = answer
        guard answer == .granted else { return (artwork, isArtworkCurrent) = (nil, false) }
        if let position = await track.app.currentPosition(), !Task.isCancelled {
            self.track?.position = position
            self.track?.date = .now
        }
        guard artworkToo else { return }
        // A streamed track gets its cover a moment after its title.
        for delay in [0, 1.5] {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let data = await track.app.artwork(), let (small, large) = await Self.covers(data) else { continue }
            if !Task.isCancelled { (artwork, largeArtwork, isArtworkCurrent) = (small, large, true) }
            return
        }
        if !Task.isCancelled { artwork = nil }
    }

    /// They come at up to 3000 pixels.
    @concurrent private nonisolated static func covers(_ data: Data) async -> (small: CGImage, large: CGImage)? {
        guard let small = thumbnail(data, side: 128), let large = thumbnail(data, side: 640) else { return nil }
        return (small, large)
    }

    nonisolated static func thumbnail(_ data: Data, side: Int) -> CGImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side,
                                        kCGImageSourceShouldCacheImmediately: true]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
