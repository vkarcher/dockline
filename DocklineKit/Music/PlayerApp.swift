import AppKit

/// A music app that can be followed and driven through Apple Events.
public nonisolated enum PlayerApp: String, CaseIterable, Sendable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    /// Posted by the app itself at each change of track or state.
    var notification: Notification.Name {
        switch self {
        case .music: .init("com.apple.Music.playerInfo")
        case .spotify: .init("com.spotify.client.PlaybackStateChanged")
        }
    }

    var title: String { self == .music ? String(localized: "Musique") : "Spotify" }

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }

    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) }

    public enum Command: Sendable { case playPause, next, previous }

    private func code(for command: Command) -> (AEEventClass, AEEventID) {
        switch (self, command) {
        case (.music, .playPause): (fourCC("hook"), fourCC("PlPs"))
        case (.music, .next): (fourCC("hook"), fourCC("Next"))
        // Back to the start of the track first, as Music's own button.
        case (.music, .previous): (fourCC("hook"), fourCC("Back"))
        case (.spotify, .playPause): (fourCC("spfy"), fourCC("PlPs"))
        case (.spotify, .next): (fourCC("spfy"), fourCC("Next"))
        case (.spotify, .previous): (fourCC("spfy"), fourCC("Prev"))
        }
    }

    // MARK: - Apple Events

    enum Permission { case granted, denied, notAsked, notRunning }

    /// Shows the system prompt only when asked to, from an explicit button.
    @concurrent func permission(asking: Bool = false) async -> Permission {
        guard let target = NSAppleEventDescriptor(bundleIdentifier: rawValue).aeDesc else { return .notRunning }
        return switch AEDeterminePermissionToAutomateTarget(target, typeWildCard, typeWildCard, asking) {
        case noErr: .granted
        case OSStatus(errAEEventNotPermitted): .denied
        case -1744: .notAsked // errAEEventWouldRequireUserConsent, absent from the Swift headers.
        default: .notRunning
        }
    }

    /// Without a window or a sound: macOS only asks about an app that runs.
    func launchHidden() async {
        guard !isRunning, let url else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        (configuration.activates, configuration.hides, configuration.addsToRecentItems) = (false, true, false)
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    @concurrent func send(_ command: Command) async {
        let (eventClass, id) = code(for: command)
        _ = send(event(eventClass, id))
    }

    @concurrent func seek(to position: Double) async { set(.property("pPos"), to: .init(double: position)) }

    func set(_ object: NSAppleEventDescriptor, to value: NSAppleEventDescriptor) {
        let event = event(fourCC("core"), fourCC("setd"))
        event.setParam(object, forKeyword: keyDirectObject)
        event.setParam(value, forKeyword: fourCC("data"))
        _ = send(event)
    }

    /// What is loaded now, for a player already running when the widget appears.
    @concurrent func nowPlaying() async -> NowPlaying? {
        guard let state = get(.property("pPlS"))?.enumCodeValue else { return nil }
        // « stopped »
        guard state != fourCC("kPSS") else { return nil }
        let track = NSAppleEventDescriptor.property("pTrk")
        guard let title = get(.property("pnam", of: track))?.stringValue else { return nil }
        let duration = get(.property("pDur", of: track))?.doubleValue ?? 0
        return NowPlaying(app: self, title: title,
                          artist: get(.property("pArt", of: track))?.stringValue ?? "",
                          album: get(.property("pAlb", of: track))?.stringValue ?? "",
                          // Seconds from Music, milliseconds from Spotify.
                          duration: self == .spotify ? duration / 1000 : duration,
                          isPlaying: state == fourCC("kPSP"), position: position() ?? 0, date: .now)
    }

    @concurrent func currentPosition() async -> Double? { position() }

    private func position() -> Double? { get(.property("pPos"))?.doubleValue }

    /// The cover of the current track: Music hands over the image, Spotify the address of one.
    @concurrent func artwork() async -> Data? {
        let track = NSAppleEventDescriptor.property("pTrk")
        switch self {
        case .music:
            return get(.property("pRaw", of: .element("cArt", at: 1, of: track)))?.data
        case .spotify:
            guard let address = get(.property("aUrl", of: track))?.stringValue, let url = URL(string: address),
                  url.scheme == "https", url.host()?.hasSuffix(".scdn.co") == true || url.host()?.hasSuffix(".spotifycdn.com") == true
            else { return nil }
            return try? await URLSession.shared.data(from: url).0
        }
    }

    func get(_ object: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let event = event(fourCC("core"), fourCC("getd"))
        event.setParam(object, forKeyword: keyDirectObject)
        return send(event)?.paramDescriptor(forKeyword: keyDirectObject)
    }

    func event(_ eventClass: AEEventClass, _ id: AEEventID) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(eventClass: eventClass, eventID: id, targetDescriptor: .init(bundleIdentifier: rawValue),
                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    }

    /// Never launches the player, and never shows a permission prompt: the caller has checked the grant.
    func send(_ event: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        guard isRunning else { return nil }
        return try? event.sendEvent(options: [.waitForReply, .neverInteract, .init(rawValue: UInt(kAEDoNotPromptForUserConsent))], timeout: 3)
    }
}

nonisolated func fourCC(_ code: String) -> FourCharCode { code.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }

nonisolated extension NSAppleEventDescriptor {
    static func property(_ code: String, of container: NSAppleEventDescriptor = .null()) -> NSAppleEventDescriptor {
        object("prop", form: "prop", key: .init(typeCode: fourCC(code)), of: container)
    }

    static func element(_ code: String, at index: Int32, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        object(code, form: "indx", key: .init(int32: index), of: container)
    }

    /// An object specifier: a record coerced to `obj `.
    static func object(_ type: String, form: String, key: NSAppleEventDescriptor,
                               of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(.init(typeCode: fourCC(type)), forKeyword: fourCC("want"))
        record.setDescriptor(.init(enumCode: fourCC(form)), forKeyword: fourCC("form"))
        record.setDescriptor(key, forKeyword: fourCC("seld"))
        record.setDescriptor(container, forKeyword: fourCC("from"))
        return record.coerce(toDescriptorType: fourCC("obj ")) ?? record
    }
}
