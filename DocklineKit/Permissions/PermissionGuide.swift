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
        // The window is followed at each frame, the access read once a second: reading it can cost a refusal in the system log.
        while card.outcome == nil {
            if ticks % 30 == 0, await isGranted() {
                card.isGranted = true
                try? await Task.sleep(for: .seconds(1.2))
                return .granted
            }
            if let settings = SystemSettingsWindow.current {
                if settings.isInFront { wasInFront = true }
                panel.follow(settings)
            } else {
                panel.orderOut(nil)
                if wasInFront ? !SystemSettingsWindow.isRunning : ticks > 600 { return await isGranted() ? .granted : .stopped }
            }
            // The owner came back to the app: the guide is over, whatever the answer.
            if wasInFront, NSApp.isActive { return await isGranted() ? .granted : .stopped }
            ticks += 1
            do { try await Task.sleep(for: .milliseconds(33)) } catch { return .stopped }
        }
        return card.outcome ?? .stopped
    }
}

/// Where the window of System Settings is. Its bounds are readable without any access.
struct SystemSettingsWindow {
    /// AppKit coordinates.
    let frame: CGRect
    /// Another app covers it otherwise, and the card would float over that one.
    let isInFront: Bool

    private static var app: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first }

    static var isRunning: Bool { app != nil }

    static var current: SystemSettingsWindow? {
        guard let app, let screen = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] else { return nil }
        let frames = windows.compactMap { window -> CGRect? in
            guard window[kCGWindowOwnerPID] as? pid_t == app.processIdentifier, window[kCGWindowLayer] as? Int == 0,
                  let bounds = window[kCGWindowBounds] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        // The largest: a sheet or a popover is a window of its own.
        guard let frame = frames.max(by: { $0.width * $0.height < $1.width * $1.height }), frame.height > 200 else { return nil }
        return SystemSettingsWindow(frame: CGRect(x: frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height),
                                    isInFront: app.isActive)
    }
}
