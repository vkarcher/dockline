import AppKit
import Observation

/// What a request for an access ended with.
public enum PermissionOutcome: Sendable { case granted, skipped, stopped }

/// Opens a list of System Settings and keeps a card beside its window: what to turn on there.
/// The idea comes from PermissionFlow (github.com/jaywcjlove/PermissionFlow, MIT).
@Observable
public final class PermissionGuide {
    public static let shared = PermissionGuide()

    /// Several accesses are asked in a row: the card then offers to pass to the next one.
    @ObservationIgnored public var isSequence = false

    /// The one on screen; a newer guide replaces it.
    @ObservationIgnored private var current: PermissionGuidePanel?

    private init() {}

    /// Without `isGranted`, the list tells by itself, when macOS lets it.
    @discardableResult
    public func open(_ list: PrivacySettings, until isGranted: (@MainActor () async -> Bool)? = nil) async -> PermissionOutcome {
        let isGranted = isGranted ?? { await list.isKnownGranted }
        guard let url = list.url else { return .stopped }
        NSWorkspace.shared.open(url)
        // Opened to look at the list, not to be let in.
        if await isGranted() { return .granted }
        let card = PermissionCard(list: list, offersSkip: isSequence)
        let panel = PermissionGuidePanel(card: card)
        current?.card.outcome = .stopped
        current = panel
        defer {
            panel.close()
            if current === panel { current = nil }
        }
        var ticks = 0, wasInFront = false
        // The panel follows the window by itself; here, whether there is one, and once a second whether the access came.
        while card.outcome == nil {
            if ticks % 10 == 0, await isGranted() {
                card.isGranted = true
                panel.follow(SystemSettingsWindow.current)
                try? await Task.sleep(for: .seconds(1.2))
                return .granted
            }
            panel.follow(SystemSettingsWindow.current)
            if let settings = panel.settings {
                if settings.isInFront { wasInFront = true }
            } else if wasInFront ? !SystemSettingsWindow.isRunning : ticks > 200 {
                return await isGranted() ? .granted : .stopped
            }
            // The owner came back to the app: the guide is over, whatever the answer.
            if wasInFront, NSApp.isActive { return await isGranted() ? .granted : .stopped }
            ticks += 1
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return .stopped }
        }
        return card.outcome ?? .stopped
    }
}

/// Where the window of System Settings is. Its bounds are readable without any access.
struct SystemSettingsWindow {
    private let app: NSRunningApplication
    private let id: CGWindowID
    /// AppKit coordinates.
    let frame: CGRect
    /// The window of a list's « + » button, where an app is chosen.
    let isPicker: Bool

    /// Another app covers it otherwise, and the card would float over that one.
    var isInFront: Bool { app.isActive }

    private static var app: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first }

    static var isRunning: Bool { app != nil }

    /// Searched among every window on screen.
    static var current: SystemSettingsWindow? {
        guard let app, let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] else { return nil }
        let found = windows.compactMap { SystemSettingsWindow(app: app, description: $0) }
        // The largest: a sheet or a popover is a window of its own, and a question is narrower than the picker.
        return found.first { $0.isPicker && $0.frame.width > 500 }
            ?? found.filter { !$0.isPicker }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }.flatMap { $0.frame.height > 200 ? $0 : nil }
    }

    /// The same window now, read alone: cheap enough for each frame. Nil once it left the screen.
    var updated: SystemSettingsWindow? {
        guard let description = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[CFString: Any]])?.first,
              description[kCGWindowIsOnscreen] as? Bool == true else { return nil }
        return SystemSettingsWindow(app: app, description: description)
    }

    private init?(app: NSRunningApplication, description: [CFString: Any]) {
        guard description[kCGWindowOwnerPID] as? pid_t == app.processIdentifier, let layer = description[kCGWindowLayer] as? Int,
              [NSWindow.Level.normal.rawValue, NSWindow.Level.modalPanel.rawValue].contains(layer),
              let id = description[kCGWindowNumber] as? CGWindowID, let bounds = description[kCGWindowBounds] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds), let screen = NSScreen.screens.first else { return nil }
        self.app = app
        self.id = id
        isPicker = layer == NSWindow.Level.modalPanel.rawValue
        self.frame = CGRect(x: frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    }
}
