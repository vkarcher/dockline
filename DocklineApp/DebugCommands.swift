#if DEBUG
import AppKit
@testable import DocklineKit
import SwiftUI

/// Command-line entries of the Debug build, run before the app starts so they open no window.
enum DebugCommands {
    /// True when the arguments named a command, which has then run.
    static func run(_ arguments: [String]) -> Bool {
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        if arguments.contains("--self-check") {
            DockWidgetsSelfCheck.run()
            MediaSelfCheck.run()
            print("self-check passed")
        } else if let directory = value(after: "--render-dock") {
            OffscreenRenders.run(into: URL(filePath: directory))
        } else if let directory = value(after: "--render-media") {
            MediaRenders.run(into: URL(filePath: directory))
        } else if let directory = value(after: "--render-settings") {
            renderSettings(into: URL(filePath: directory))
        } else if let seconds = value(after: "--bench-dock").flatMap(Double.init) {
            DockWidgetsBenchmark.run(seconds: seconds, drawing: !arguments.contains("--sources-only"))
        } else if let unknown = arguments.first(where: { $0.hasPrefix("--") }) {
            // A mistyped flag must not start a second app beside the installed one.
            print("unknown command \(unknown)")
        } else {
            return false
        }
        return true
    }

    private static func renderSettings(into directory: URL) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let widgets = DockWidgets(monitor: Monitor(), historyFolder: directory.appending(path: "history"))
        widgets.options.isSample = true
        widgets.batteries.show(DockWidgets.sampleBatteries)
        widgets.options.batteries = BatteryPreferences(devices: DockWidgets.sampleBatteries.map { .init(id: $0.id, original: $0.name) }, warnsWhenLow: true)
        for tab in SettingsTab.allCases {
            for dark in [false, true] {
                OffscreenRenders.save(SettingsPage(tab: tab, widgets: widgets).frame(width: 600, height: tab == .widgets ? 1700 : 620),
                                      "settings-\(tab)-\(dark ? "dark" : "light")", dark: dark, into: directory)
            }
        }
    }
}
#endif
