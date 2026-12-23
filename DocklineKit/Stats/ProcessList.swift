import AppKit
import Observation
import SwiftUI

/// The apps that use the processor or the memory, read every three seconds while a list shows them, never otherwise.
@Observable
final class AppUsages {
    enum State { case reading, failed, ready }

    private(set) var all: [AppUsage] = []
    private(set) var state = State.reading
    @ObservationIgnored private var last: (processes: [ProcessReading], date: ContinuousClock.Instant)?

    nonisolated enum Order: DrawerPage {
        case cpu, memory

        var title: LocalizedStringResource { self == .cpu ? "Processeur" : "Mémoire" }
        var symbol: String { self == .cpu ? "cpu" : "memorychip" }
    }

    /// Runs until the calling view's task is cancelled.
    func watch() async {
        #if DEBUG
        if isSample { return }
        #endif
        // A rate needs two readings: the second one comes early, then the pace is slow. An old reading says nothing.
        last = nil
        var pause = Duration.seconds(1)
        while !Task.isCancelled {
            let processes = await ProcessTable.read(), now = ContinuousClock.now
            guard !Task.isCancelled else { return }
            if processes.isEmpty {
                state = .failed
            } else {
                let elapsed = last.map { ($0.date.duration(to: now)) / .seconds(1) } ?? 0
                let usages = await ProcessTable.usages(from: last?.processes ?? [], to: processes, elapsed: elapsed)
                guard !Task.isCancelled else { return }
                // One reading gives no rate: its order would mean nothing.
                if last != nil {
                    all = usages
                    state = .ready
                }
                last = (processes, now)
            }
            do { try await Task.sleep(for: pause) } catch { return }
            pause = .seconds(3)
        }
    }

    /// Asks, never forces: an app with unsaved work puts its question to the owner.
    func quit(_ usage: AppUsage) {
        // Its own path only: Simulator runs from inside Xcode.
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleURL.map { URL(filePath: usage.id).standardizedFileURL == $0.standardizedFileURL } ?? false }
        if !apps.isEmpty {
            apps.forEach { $0.terminate() }
        } else {
            // The list is up to three seconds old: a number may belong to another program by now.
            for (process, program) in usage.processes where ProcessOwner.executable(of: process) == program { kill(process, SIGTERM) }
        }
    }

    /// The biggest first; a name breaks ties, so idle rows do not swap places.
    static func sorted(_ usages: [AppUsage], by order: Order, matching query: String = "") -> [AppUsage] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return usages.filter { query.isEmpty || $0.name.localizedStandardContains(query) }.sorted {
            let (left, right) = order == .cpu ? ($0.cpu ?? 0, $1.cpu ?? 0) : ($0.memory, $1.memory)
            return left == right ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : left > right
        }
    }

    #if DEBUG
    func show(_ usages: [AppUsage]) {
        all = usages
        state = .ready
        isSample = true
    }
    @ObservationIgnored private var isSample = false
    #endif
}

struct ProcessRows: View {
    let usages: AppUsages
    let order: AppUsages.Order
    var query = ""
    var limit = Int.max
    /// The row asked to quit, until it is confirmed or the pointer leaves it.
    @State private var quitting: String?

    var body: some View {
        let rows = AppUsages.sorted(usages.all, by: order, matching: query).prefix(limit)
        switch usages.state {
        case .reading: ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 8)
        case .failed: note("Les apps n’ont pas pu être lues. Nouvel essai dans 3 s.")
        case .ready where rows.isEmpty: note("Aucune app")
        case .ready:
            LazyVStack(spacing: 0) {
                ForEach(rows) { row($0) }
            }
        }
    }

    private func row(_ usage: AppUsage) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(verbatim: usage.name).font(.system(size: 11.5, weight: .semibold)).truncationMode(.middle)
                Spacer(minLength: 0)
                if quitting != usage.id { Text(verbatim: figure(usage)).font(.system(size: 11, weight: .semibold, design: .monospaced)) }
            }
            .accessibilityElement(children: .combine)
            .help(Text(verbatim: usage.id))
            if quitting == usage.id {
                Button {
                    usages.quit(usage)
                    quitting = nil
                } label: {
                    // Commands of one name share a row, and all of them stop.
                    if usage.isApp || usage.processes.count < 2 { Text("Quitter") } else { Text("Quitter les \(usage.processes.count)") }
                }
                .buttonStyle(.borderedProminent).tint(.red).buttonBorderShape(.capsule).controlSize(.mini)
            } else if usage.canQuit {
                Button { quitting = usage.id } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.red).frame(width: 14, height: 20).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel(Text("Quitter \(usage.name)")).help(Text("Quitter \(usage.name)"))
            } else {
                Color.clear.frame(width: 14, height: 1)
            }
        }
        .lineLimit(1)
        .frame(height: 28)
        .onHover { if !$0, quitting == usage.id { quitting = nil } }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 8)
    }

    private func figure(_ usage: AppUsage) -> String {
        switch order {
        // Of one core, as Activity Monitor counts: an app on four cores shows 400 %.
        case .cpu: usage.cpu.map { "\(MetricFormat.number($0 * 100 * Double(ProcessInfo.processInfo.activeProcessorCount), decimals: 1))\(MetricFormat.space)%" } ?? MetricFormat.pending
        // In binary units, as the memory figure above the list.
        case .memory: usage.memory >= 1_073_741_824 ? "\(MetricFormat.gibibytes(usage.memory))\(MetricFormat.space)Go"
            : "\(Int(usage.memory / 1_048_576))\(MetricFormat.space)Mo"
        }
    }
}

struct ProcessSearch: View {
    let usages: AppUsages
    let query: String
    let close: () -> Void
    @State private var order = AppUsages.Order.cpu

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DrawerTabs(selection: $order) { DrawerTool(symbol: "xmark", title: "Fermer la recherche", action: close) }
                .padding(.horizontal, DockWidgetMetrics.drawerPadding)
            ScrollView { ProcessRows(usages: usages, order: order, query: query).padding(.horizontal, DockWidgetMetrics.textInset) }.fadesAtEnds()
        }
    }
}
