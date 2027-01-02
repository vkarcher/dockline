#if DEBUG
import AppKit
import SwiftUI

/// Renders the real views to PNG files in windows that are never put on screen.
/// Liquid Glass and the window's own materials draw flat this way: only layout, type and controls can be compared.
enum OffscreenRenders {
    static func run(into directory: URL) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let monitor = Monitor()
        // The sample history goes beside the renders, never into the owner's own.
        let widgets = DockWidgets(monitor: monitor, historyFolder: directory.appending(path: "history"))
        widgets.options.isSample = true
        widgets.showSamples()
        for dark in [false, true] {
            (widgets.options.statsPage, widgets.options.weatherPage, widgets.options.calendarPage, widgets.options.musicPage) = (.overview, .now, .brief, .upNext)
            for (name, view) in DockWidgetsRenders.views(widgets) {
                monitor.showSamples(sampleHistory())
                save(view, "\(name)-\(dark ? "dark" : "light")", dark: dark, into: directory)
            }
            for (name, draw) in [("battery", PowerDraw(load: 13.4, minutesLeft: 187)), ("cable", PowerDraw(load: 13.4, cable: 42, charger: 96, minutesLeft: 52, isPluggedIn: true))] {
                PowerDraw.sample = draw
                save(DockWidgetsRenders.drawer(widgets, .batteries, .full, name).view, "power-\(name)-\(dark ? "dark" : "light")", dark: dark, into: directory)
            }
            for page in DockWidgetsRenders.pages {
                page.prepare(widgets.options)
                monitor.showSamples(sampleHistory())
                let (name, view) = DockWidgetsRenders.drawer(widgets, page.widget, .full, page.name)
                save(view, "\(name)-\(dark ? "dark" : "light")", dark: dark, into: directory)
            }
            save(DockWidgetsRenders.trackRows, "dock-tracks-\(dark ? "dark" : "light")", dark: dark, into: directory)
            save(StatsDetail(widgets: widgets, page: .cpu).frame(width: 280, height: 330), "stats-history-\(dark ? "dark" : "light")", dark: dark, into: directory)
            let (name, view) = DockWidgetsRenders.drawer(widgets, .stats, .full, "stats-search", query: "a")
            save(view, "\(name)-\(dark ? "dark" : "light")", dark: dark, into: directory)
        }
    }

    static func sampleHistory() -> [MonitorSample] {
        (0..<60).map { index in
            let x = Double(index)
            let wave = sin(x * 0.37) * 0.5 + sin(x * 0.13 + 3) * 0.35 + sin(x * 1.7 + 5) * 0.15
            return MonitorSample(date: .now - Double(60 - index), cpu: 0.23 + 0.16 * wave,
                                 memory: (12.6e9 + 0.4e9 * wave, 34_359_738_368),
                                 network: (2.4e6 * (1 + wave), 180e3 * (1 + wave / 2)),
                                 disk: (412e9, 1e12), battery: SystemSampler.Battery(level: 52 + index * 34 / 59, isCharging: false),
                                 memoryPressure: 0.3 + 0.1 * wave, diskActivity: (4e6 * (1 + wave), 1e6), gpu: 0.2 + 0.15 * wave,
                                 cpuSplit: (0.15 + 0.1 * wave, 0.08), cachedMemory: 9.1e9, diskOperations: (420, 160))
        }
    }

    /// The start of the names to render, when not all of them.
    static var only: String?

    static func save(_ view: some View, _ name: String, dark: Bool, into directory: URL) {
        if let only, !name.hasPrefix(only) { return }
        let backdrop = LinearGradient(colors: dark ? [Color(white: 0.12), Color(red: 0.16, green: 0.2, blue: 0.3)]
                                                   : [Color(red: 0.86, green: 0.89, blue: 0.93), Color(red: 0.93, green: 0.88, blue: 0.84)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
        let host = NSHostingView(rootView: view.background(backdrop))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = host.appearance
        window.contentView = host
        // Lets SwiftUI lay out and run its first update before the capture; the window is never ordered in.
        RunLoop.main.run(until: .now + 1.5)
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            print("failed: \(name)")
            return
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        do {
            try bitmap.representation(using: .png, properties: [:])?.write(to: directory.appending(path: "\(name).png"))
            print("wrote \(name).png")
        } catch {
            print("failed to write \(name): \(error.localizedDescription)")
        }
    }
}
#endif
