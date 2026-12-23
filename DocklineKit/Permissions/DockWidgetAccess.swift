import CoreLocation

/// The accesses the widgets use, for an app that asks for all of them in one place.
public enum DockWidgetAccess: CaseIterable, Sendable { case calendar, music, library, location, notifications }

extension DockWidgets {
    /// Nil when it cannot be told: macOS answers for a music app only while that app runs.
    public func isGranted(_ access: DockWidgetAccess) async -> Bool? {
        switch access {
        case .calendar:
            agenda.refreshPermission()
            return agenda.permission == .granted
        case .music:
            let answer = await PlayerApp.music.permission()
            return answer == .notRunning ? nil : answer == .granted
        case .library:
            guard music.readsLibrary else { return false }
            return await MusicLibrary.isReadable()
        case .location: return await PrivacySettings.location.isKnownGranted
        case .notifications:
            await alerts.refreshPermission()
            return alerts.permission == .granted
        }
    }

    /// Shows macOS's own prompt the first time; after a refusal, the list of System Settings with the guide.
    public func request(_ access: DockWidgetAccess) async -> PermissionOutcome {
        let outcome = await askOrGuide(access)
        // Read again here, so that the widgets follow at once.
        return await isGranted(access) == true ? .granted : outcome
    }

    private func askOrGuide(_ access: DockWidgetAccess) async -> PermissionOutcome {
        let guide = PermissionGuide.shared
        switch access {
        case .calendar:
            guard agenda.permission == .notAsked else { return await guide.open(.calendars) }
            await agenda.requestPermission()
        case .music:
            await PlayerApp.music.launchHidden()
            guard await PlayerApp.music.permission() != .denied else { return await guide.open(.automation) }
            if await PlayerApp.music.permission(asking: true) == .granted { music.requestPermission() }
        case .library:
            // Off, it was never asked for here: the first reading shows the prompt.
            let wasAsked = music.readsLibrary
            music.readsLibrary = true
            if await !MusicLibrary.isReadable(), wasAsked { return await guide.open(.mediaLibrary) }
        case .location:
            let manager = CLLocationManager()
            guard manager.authorizationStatus == .notDetermined else { return await guide.open(.location) }
            manager.requestWhenInUseAuthorization()
            await wait { manager.authorizationStatus != .notDetermined }
        case .notifications:
            guard alerts.permission != .denied else { return await guide.open(.notifications) }
            // A banner that a Focus can hide: the answer may never come.
            Task { await alerts.requestPermission() }
            await wait { [alerts] in alerts.permission == .granted || alerts.permission == .denied }
        }
        return .skipped
    }

    /// Half a minute at most.
    private func wait(until isAnswered: () -> Bool) async {
        for _ in 0..<60 where !isAnswered() { try? await Task.sleep(for: .milliseconds(500)) }
    }
}
