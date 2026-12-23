import AppKit

/// The lists of System Settings, Privacy & Security, where an access is given.
public enum PrivacySettings: String {
    case accessibility = "Privacy_Accessibility", allFiles = "Privacy_AllFiles", automation = "Privacy_Automation"
    case calendars = "Privacy_Calendars", screenRecording = "Privacy_ScreenCapture", audioCapture = "Privacy_AudioCapture"
    case mediaLibrary = "Privacy_Media"

    public func open() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(rawValue)") else { return }
        NSWorkspace.shared.open(url)
    }
}
