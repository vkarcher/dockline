import AppKit
import CoreLocation
import EventKit
import UserNotifications

/// The lists of System Settings where an access is given.
public enum PrivacySettings: String {
    case accessibility = "Privacy_Accessibility", allFiles = "Privacy_AllFiles", automation = "Privacy_Automation"
    case calendars = "Privacy_Calendars", screenRecording = "Privacy_ScreenCapture", audioCapture = "Privacy_AudioCapture"
    case mediaLibrary = "Privacy_Media", location = "Privacy_LocationServices", notifications

    /// These lists have a « + »; the others show an app once it has asked.
    var acceptsApps: Bool { [.accessibility, .allFiles, .screenRecording].contains(self) }

    var url: URL? {
        self == .notifications
            ? URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(HostApp.identifier)")
            : URL(string: "x-apple.systempreferences:com.apple.preference.security?\(rawValue)")
    }

    /// Opens the list with the guide beside it. The guide leaves with System Settings, or once `isGranted` says so.
    public func open(until isGranted: (@MainActor () async -> Bool)? = nil) {
        Task { await PermissionGuide.shared.open(self, until: isGranted) }
    }

    /// False for the lists only the host app uses: it passes its own test.
    var isKnownGranted: Bool {
        get async {
            switch self {
            case .accessibility: return AXIsProcessTrusted()
            case .calendars: return EKEventStore.authorizationStatus(for: .event) == .fullAccess
            case .screenRecording: return CGPreflightScreenCaptureAccess()
            case .location: return CLLocationManager().authorizationStatus == .authorizedAlways
            case .notifications: return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
            case .mediaLibrary: return await MusicLibrary.isReadable()
            case .automation:
                let answers = [await PlayerApp.music.permission(), await PlayerApp.spotify.permission()]
                return answers.contains(.granted) && !answers.contains(.denied)
            case .allFiles, .audioCapture: return false
            }
        }
    }
}
