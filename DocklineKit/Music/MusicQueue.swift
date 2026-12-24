import Foundation

nonisolated struct QueuedTrack: Identifiable, Equatable, Sendable, Decodable {
    /// Its place in the queue, in the player's own words.
    let id: String
    let title: String
    let artist: String
    /// A small JPEG, absent from the first reading.
    var cover: Data?
}

/// Music's own waiting list, songs added by hand and shuffle included. Its dictionary has no word for it: macOS's
/// MediaRemote does, but answers only to Apple's programs, hence `osascript`.
nonisolated enum MusicQueue {
    /// What plays after the current track. Titles come in a tenth of a second, covers in up to a second.
    static func read(covers: Bool) async -> [QueuedTrack]? {
        guard let output = await run("read", covers ? "covers" : "titles") else { return nil }
        return parse(output)
    }

    /// Just after a change, macOS may still name the track before: the one playing is then the first to follow.
    static func following(_ current: NowPlaying, in queue: [QueuedTrack], known: [QueuedTrack]) -> [QueuedTrack] {
        let isLate = queue.first.map { $0.title == current.title && $0.artist == current.artist } ?? false
        let covers = Dictionary(known.map { ($0.id, $0.cover) }) { first, _ in first }
        return queue.dropFirst(isLate ? 1 : 0).map { track in
            var track = track
            track.cover = track.cover ?? covers[track.id] ?? nil
            return track
        }
    }

    static func play(_ track: QueuedTrack) async { _ = await run("play", track.id) }

    static func parse(_ output: Data) -> [QueuedTrack]? { try? JSONDecoder().decode([QueuedTrack].self, from: output) }

    private static func run(_ arguments: String...) async -> Data? {
        await ProcessOutput.read("/usr/bin/osascript", ["-l", "JavaScript", "-e", script] + arguments)
    }

    /// 131 is « PlayItemInPlaybackQueue ». The first item is the current track. A cover is asked at twice its 28 points.
    private static let script = #"""
        ObjC.import('Foundation')
        $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load
        const named = name => $.NSClassFromString(name)
        const missing = value => value === undefined || value === null || (typeof value.isNil === 'function' && value.isNil())
        const text = value => { const string = ObjC.unwrap(value); return typeof string === 'string' ? string : '' }
        const wait = seconds => $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(seconds))

        function run([action, argument]) {
          const music = named('MRDestination').localDestination
          music.setClient(named('MRClient').alloc.initWithBundleIdentifier('com.apple.Music'))
          if (action === 'play') {
            const options = $.NSMutableDictionary.dictionary
            options.setObjectForKey($(argument), 'kMRMediaRemoteOptionContentItemID')
            const request = named('MRNowPlayingRequest').alloc.initWithDestination(music)
            request.sendCommandOptionsQueueCompletion(131, options, $(), $())
            wait(0.5)
            // Chosen while paused, a track stays paused: 0 is « Play ».
            request.sendCommandOptionsQueueCompletion(0, $(), $(), $())
            wait(0.2)
            return ''
          }
          const covers = argument === 'covers'
          const request = named('MRPlaybackQueueRequest').defaultPlaybackQueueRequest
          request.setIncludeMetadata(true)
          request.setLocation(0)
          request.setLength(31)
          if (covers) {
            request.setArtworkWidth(56)
            request.setArtworkHeight(56)
            request.setRequestedArtworkFormats($(['MRContentItemArtworkFormatStandard']))
          }
          const configuration = named('MRNowPlayingControllerConfiguration').alloc.initWithDestination(music)
          configuration.setPlaybackQueueRequest(request)
          configuration.setRequestPlaybackQueue(true)
          const controller = named('MRNowPlayingController').alloc.initWithConfiguration(configuration)
          controller.beginLoadingUpdates
          const cover = item => missing(item.artwork) || missing(item.artwork.imageData) ? null : item.artwork.imageData
          let items = []
          for (const start = Date.now(); Date.now() - start < 1500;) {
            wait(0.02)
            const response = controller.response
            if (missing(response) || missing(response.playbackQueue) || missing(response.playbackQueue.contentItems)) continue
            items = ObjC.unwrap(response.playbackQueue.contentItems)
            if (!covers || items.every(item => missing(item.metadata) || !item.metadata.artworkAvailable || cover(item))) break
          }
          return JSON.stringify(items.slice(1).filter(item => !missing(item.metadata)).map(item => ({
            id: text(item.identifier), title: text(item.metadata.title), artist: text(item.metadata.trackArtistName),
            cover: covers && cover(item) ? text(cover(item).base64EncodedStringWithOptions(0)) : null
          })))
        }
        """#
}
