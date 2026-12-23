import AppKit
import DocklineKit

@main
enum Main {
    static func main() {
        #if DEBUG
        if DebugCommands.run(CommandLine.arguments) { return }
        #else
        // The commands are in the Debug build only: here a flag would start a second app beside the installed one.
        if CommandLine.arguments.contains(where: { $0.hasPrefix("--") }) { return print("commands need the Debug build") }
        #endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let widgets = DockWidgets(monitor: Monitor(), historyFolder: .applicationSupportDirectory.appending(path: "Dockline/History"))
    private lazy var settings = SettingsWindowController(widgets: widgets)

    func applicationDidFinishLaunching(_ notification: Notification) {
        widgets.openSettings = { [weak self] in self?.settings.show(.widgets) }
        widgets.hasBatteries = true
        widgets.start()
        // Without the grant no widget can show, so nothing on screen would tell that the app runs.
        if !Accessibility.shared.isTrusted { settings.show(.general) }
    }

    /// The app has no icon in the Dock or the menu bar: opening it again leads to its settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        settings.show(.general)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { widgets.willQuit() }
}
