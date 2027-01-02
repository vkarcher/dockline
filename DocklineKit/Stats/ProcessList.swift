import AppKit
import Observation
import SwiftUI

/// The apps that use the processor or the memory, read every three seconds while a list shows them, never otherwise.
@Observable
public final class AppUsages {
    enum State { case reading, failed, ready }

    public private(set) var all: [AppUsage] = []
    private(set) var state = State.reading
    @ObservationIgnored private var last: (processes: [ProcessReading], date: ContinuousClock.Instant, hasNetwork: Bool)?
    /// Whether `all` holds the network rates, which take two readings of their own.
    private(set) var hasNetwork = false

    public nonisolated enum Order: DrawerPage, Sendable {
        case cpu, memory, power

        /// The search's own: the watts have their page, with the batteries.
        public static let allCases: [Order] = [.cpu, .memory]

        public var id: Self { self }

        var title: LocalizedStringResource { self == .cpu ? "Processeur" : self == .memory ? "Mémoire" : "Consommation" }
        var symbol: String { self == .cpu ? "cpu" : self == .memory ? "memorychip" : "bolt" }

        fileprivate func value(_ usage: AppUsage) -> Double {
            switch self {
            case .cpu: usage.cpu ?? 0
            case .memory: usage.memory
            case .power: usage.power ?? 0
            }
        }
    }

    @ObservationIgnored private var watchers = 0
    @ObservationIgnored private var networkWatchers = 0
    @ObservationIgnored private var reader: Task<Void, Never>?

    /// Reads for as long as the calling view's task lives. The drawer and the window share one reader.
    public func watch(network: Bool = false) async {
        #if DEBUG
        if isSample { return }
        #endif
        watchers += 1
        if network { networkWatchers += 1 }
        // A second reading soon after the first gives the new column its rates at once.
        if reader == nil || network && networkWatchers == 1 {
            reader?.cancel()
            reader = Task { [weak self] in await self?.read() }
        }
        // Suspends until the view's task is cancelled.
        try? await Task.sleep(for: .seconds(1_000_000_000))
        watchers -= 1
        if network {
            networkWatchers -= 1
            // The rates kept are from this visit, not from the next one.
            if networkWatchers == 0 { hasNetwork = false }
        }
        if watchers == 0 {
            reader?.cancel()
            reader = nil
        }
    }

    private func read() async {
        // A rate needs two readings: the second one comes early, then the pace is slow. An old reading says nothing.
        if let last, last.date.duration(to: .now) > .seconds(10) { state = .reading }
        last = nil
        var pause = Duration.seconds(1)
        while !Task.isCancelled {
            let withNetwork = networkWatchers > 0, processes = await ProcessTable.read(network: withNetwork), now = ContinuousClock.now
            guard !Task.isCancelled else { return }
            if processes.isEmpty {
                state = .failed
            } else {
                let elapsed = last.map { ($0.date.duration(to: now)) / .seconds(1) } ?? 0
                let usages = await ProcessTable.usages(from: last?.processes ?? [], to: processes, elapsed: elapsed)
                guard !Task.isCancelled else { return }
                // One reading gives no rate: its order would mean nothing.
                if let last {
                    all = usages
                    hasNetwork = last.hasNetwork && withNetwork
                    state = .ready
                }
                last = (processes, now, withNetwork)
            }
            do { try await Task.sleep(for: pause) } catch { return }
            pause = .seconds(3)
        }
    }

    /// Asks: an app with unsaved work puts its question to the owner. Forced, it loses that work.
    func quit(_ usage: AppUsage, force: Bool = false) {
        // Its own path only: Simulator runs from inside Xcode. A signal to an app's main process would skip that question.
        let owner = URL(filePath: usage.owner).standardizedFileURL
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            app.bundleURL?.standardizedFileURL == owner && (!usage.isPart || app.processIdentifier == usage.processes[0].pid)
        }
        if !apps.isEmpty {
            apps.forEach { _ = force ? $0.forceTerminate() : $0.terminate() }
        } else {
            // The list is up to three seconds old: a number may belong to another program by now.
            for process in usage.processes where ProcessOwner.executable(of: process.pid) == process.program { kill(process.pid, force ? SIGKILL : SIGTERM) }
        }
    }

    /// The biggest first; a name breaks ties, so idle rows do not swap places.
    public static func sorted(_ usages: [AppUsage], by order: Order, matching query: String = "") -> [AppUsage] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return usages.filter { query.isEmpty || $0.name.localizedStandardContains(query) }.sorted {
            let (left, right) = (order.value($0), order.value($1))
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
        // Under a twentieth of a watt, an app explains nothing.
        let rows = AppUsages.sorted(order == .power ? usages.all.filter { ($0.power ?? 0) >= 0.05 } : usages.all, by: order, matching: query).prefix(limit)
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
                    usage.quitTitle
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
        case .cpu: usage.cpuText
        case .memory: usage.memoryText
        case .power: usage.powerText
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

extension AppUsage {
    var quitTitle: Text { isGroup ? Text("Quitter les \(processes.count)") : Text("Quitter") }
}
