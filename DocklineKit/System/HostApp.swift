import Foundation

/// The app that carries the widgets, as macOS names it to the owner.
enum HostApp {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ProcessInfo.processInfo.processName
    static let identifier = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
}
