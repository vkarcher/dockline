#if DEBUG
import AppKit
import SwiftUI

/// Runs the widgets' sources and draws every widget at each sample in a window that is never shown, then prints what the
/// process cost. It leaves out the glass and the WindowServer, which only a visible bar can measure.
enum DockWidgetsBenchmark {
    static func run(seconds: Double, drawing: Bool) {
        _ = NSApplication.shared
        report("empty process", since: nil)
        let monitor = Monitor()
        let folder = FileManager.default.temporaryDirectory.appending(path: "dockline-bench")
        let widgets = DockWidgets(monitor: monitor, historyFolder: folder)
        let host = NSHostingView(rootView: HStack(spacing: DockWidgetMetrics.spacing) {
            ForEach(DockWidgetPlacement.standard) { placement in
                DockWidgetTile(widget: placement.widget, height: 48) {} content: { DockWidgetContent(widgets: widgets, placement: placement) }
                    .frame(width: DockBarSize().width(placement.form), height: 48)
            }
        }.environment(\.drawsFlatSurfaces, true))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        monitor.onSample = { sample in
            widgets.history.add(StatsRecord(sample))
            widgets.alerts.evaluate(sample)
            guard drawing else { return }
            // A window off screen never draws by itself.
            Task {
                host.layoutSubtreeIfNeeded()
                if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) { host.cacheDisplay(in: host.bounds, to: bitmap) }
            }
        }
        monitor.widgetUse = .shown
        widgets.batteries.start()
        widgets.batteries.setShown(true, in: .dock)
        widgets.music.start()
        widgets.agenda.start()
        // The start-up is paid once: the figure that matters is the one that lasts.
        RunLoop.main.run(until: .now + 10)
        let before = report("after 10 s", since: nil)
        RunLoop.main.run(until: .now + seconds)
        report("over \(Int(seconds)) s", since: before)
        try? FileManager.default.removeItem(at: folder)
    }

    @discardableResult
    private static func report(_ label: String, since: (cpu: Double, time: Date)?) -> (cpu: Double, time: Date) {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let cpu = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        let share = since.map { String(format: ", %.2f %% CPU", (cpu - $0.cpu) / Date.now.timeIntervalSince($0.time) * 100) } ?? ""
        print("\(label): \(info.phys_footprint / 1_048_576) MB\(share)")
        return (cpu, .now)
    }
}
#endif
