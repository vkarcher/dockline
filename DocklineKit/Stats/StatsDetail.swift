import SwiftUI

/// One figure in full: where it stands, what it is made of, and its history.
struct StatsDetail: View {
    let widgets: DockWidgets
    let page: StatsPage
    @State private var period = StatsPeriod()

    var body: some View {
        @Bindable var options = widgets.options
        let sample = widgets.monitor.paced.last
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                headline(sample)
                if page != .network {
                    ZStack { ForEach(Array(shares(sample).enumerated()), id: \.offset) { index, share in
                        RangeBar(end: share.end, colors: [share.color, share.color], hasTrack: index == 0)
                    } }
                }
                legend(sample)
                if let order = page.order {
                    // Ten rows: the search holds the rest.
                    ProcessRows(usages: widgets.usages, order: order, limit: 10).padding(.top, 4)
                }
                if page == .storage { StorageDetails(openCleaner: widgets.openCleaner) }
                history.frame(height: 74)
                Picker("Période", selection: $options.historyRange) {
                    ForEach(StatsRange.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).controlSize(.mini).labelsHidden()
            }
            .padding(.horizontal, DockWidgetMetrics.textInset)
            .padding(.bottom, DockWidgetMetrics.drawerPadding)
        }
        .fadesAtEnds()
        .task(id: options.historyRange) {
            // One record a minute: there is nothing newer to show before the next one.
            while !Task.isCancelled {
                let read = await widgets.history.period(over: options.historyRange)
                // A month takes longer to read than an hour picked just after it.
                if Task.isCancelled { return }
                period = read
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }

    private func headline(_ sample: MonitorSample?) -> some View {
        let text = summary(sample)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: text.figure).font(.system(size: 18, weight: .bold)).monospacedDigit()
                Text(verbatim: text.detail).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(verbatim: text.trailing).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(.secondary)
            }
            if page == .memory { pressure(sample) }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func pressure(_ sample: MonitorSample?) -> some View {
        let level = SystemSampler.memoryPressureLevel().flatMap(MemoryPressureLevel.init(rawValue:)) ?? .normal
        return HStack(spacing: 4) {
            Circle().fill(level.color).frame(width: 6, height: 6)
            Text("Pression \(sample?.memoryPressure.map(MetricFormat.percent) ?? MetricFormat.pending) · \(String(localized: level.title))")
                .font(.system(size: 11, weight: .medium))
            Spacer(minLength: 0)
            Text("\(sample?.memoryUsed.map(MetricFormat.percent) ?? MetricFormat.pending) utilisés")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
        }
        .foregroundStyle(.secondary)
    }

    /// The highest value of the period at the top: the graph alone gives no scale.
    private var history: some View {
        let records = period.records
        return ZStack(alignment: .topTrailing) {
            if records.count < 2 {
                Text("L’historique se remplit minute par minute.").font(.system(size: 10)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ForEach(page.fields.reversed(), id: \.self) { field in
                    GradientGraph(field, among: page.fields, records: records, range: widgets.options.historyRange, glows: field == page.fields.first)
                        .equatable().opacity(field == page.fields.first ? 1 : 0.6)
                }
                SleepMarks(period: period, minutes: widgets.options.historyRange.minutes)
                if let field = page.fields.first, let peak = records.flatMap({ record in (field.isShare ? [field] : page.fields).compactMap { record[$0] } }).max() {
                    Text("Max \(field.text(peak))").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }

    private func summary(_ sample: MonitorSample?) -> (figure: String, detail: String, trailing: String) {
        let pending = MetricFormat.pending
        switch page {
        case .cpu, .overview:
            return (sample?.cpu.map(MetricFormat.percent) ?? pending, String(localized: "de charge"),
                    String(localized: "\(ProcessInfo.processInfo.activeProcessorCount) cœurs"))
        case .memory:
            return (memory(sample?.memory?.used), sample?.memory.map { String(localized: "sur \(MetricFormat.gibibytes($0.total)) Go") } ?? "", "")
        case .storage:
            return (disk(sample?.disk.map { $0.total - $0.free }), sample?.disk.map { String(localized: "sur \(disk($0.total))") } ?? "",
                    sample?.diskUsed.map(MetricFormat.percent) ?? "")
        case .network:
            return (sample?.network.map { "↓ \(MetricFormat.rate($0.down))" } ?? pending, sample?.network.map { "↑ \(MetricFormat.rate($0.up))" } ?? "", "")
        }
    }

    private func memory(_ bytes: Double?) -> String {
        bytes.map { "\(MetricFormat.number($0 / 1_073_741_824, decimals: 2))\(MetricFormat.space)Go" } ?? MetricFormat.pending
    }

    private func disk(_ bytes: Double?) -> String {
        guard let bytes else { return MetricFormat.pending }
        return bytes >= 1e12 ? "\(MetricFormat.number(bytes / 1e12, decimals: 2))\(MetricFormat.space)To"
            : "\(MetricFormat.number(bytes / 1e9, decimals: 2))\(MetricFormat.space)Go"
    }

    /// Drawn one over the other, so the longest comes first.
    private func shares(_ sample: MonitorSample?) -> [(end: Double, color: Color)] {
        switch page {
        case .cpu: return [(sample?.cpu ?? 0, .orange), (sample?.cpuSplit?.user ?? 0, .cyan)]
        case .memory:
            let used = sample?.memoryUsed ?? 0, cached = (sample?.cachedMemory ?? 0) / (sample?.memory?.total ?? 1)
            return [(min(used + cached, 1), .blue), (used, .memoryUse)]
        case .storage: return [(sample?.diskUsed ?? 0, .red)]
        case .overview, .network: return []
        }
    }

    @ViewBuilder private func legend(_ sample: MonitorSample?) -> some View {
        let pending = MetricFormat.pending
        switch page {
        case .overview: EmptyView()
        case .cpu:
            HStack(spacing: 0) {
                LegendFigure(color: .cyan, title: "Utilisateur", value: sample?.cpuSplit.map { MetricFormat.percent($0.user) } ?? pending)
                LegendFigure(color: .orange, title: "Système", value: sample?.cpuSplit.map { MetricFormat.percent($0.system) } ?? pending)
                LegendFigure(color: .gray, title: "Inactif", value: sample?.cpu.map { MetricFormat.percent(1 - $0) } ?? pending)
            }
        case .memory:
            // What is neither in use nor kept for files.
            let free = sample?.memory.map { max($0.total - $0.used - (sample?.cachedMemory ?? 0), 0) }
            HStack(spacing: 0) {
                LegendFigure(color: .memoryUse, title: "Utilisé", value: memory(sample?.memory?.used))
                LegendFigure(color: .blue, title: "En cache", value: memory(sample?.cachedMemory))
                LegendFigure(color: .green, title: "Libre", value: memory(free))
            }
        case .storage:
            let activity = sample?.diskActivity, count = sample?.diskOperations
            Grid(horizontalSpacing: 0, verticalSpacing: 8) {
                GridRow {
                    LegendFigure(color: .red, title: "Utilisé", value: disk(sample?.disk.map { $0.total - $0.free }))
                    LegendFigure(color: .green, title: "Libre", value: disk(sample?.disk?.free))
                }
                GridRow {
                    LegendFigure(color: .blue, symbol: "arrow.down", title: "Lecture", value: activity.map { MetricFormat.rate($0.read) } ?? pending,
                                 detail: MetricFormat.operations(count?.read))
                    LegendFigure(color: .orange, symbol: "arrow.up", title: "Écriture", value: activity.map { MetricFormat.rate($0.write) } ?? pending,
                                 detail: MetricFormat.operations(count?.write))
                }
            }
        case .network:
            HStack(spacing: 0) {
                LegendFigure(color: .blue, title: "Réception", value: sample?.network.map { MetricFormat.rate($0.down) } ?? pending)
                LegendFigure(color: .orange, title: "Envoi", value: sample?.network.map { MetricFormat.rate($0.up) } ?? pending)
            }
        }
    }
}

/// Where a night was cut out of the hour.
private struct SleepMarks: View {
    let period: StatsPeriod
    let minutes: UInt32

    var body: some View {
        GeometryReader { proxy in
            let end = period.records.last?.minute ?? 0
            ForEach(period.sleeps, id: \.self) { minute in
                let x = proxy.size.width * (1 - (Double(end) - Double(minute) + 0.5) / Double(minutes))
                VStack(spacing: 2) {
                    Rectangle().fill(.primary.opacity(0.22)).frame(width: 1)
                    Image(systemName: "moon.fill").font(.system(size: 7)).foregroundStyle(.secondary)
                }
                .frame(width: 10, height: proxy.size.height)
                .contentShape(.rect)
                .help(Text("Mac en veille ou éteint"))
                .accessibilityLabel(Text("Mac en veille ou éteint"))
                .position(x: min(max(x, 5), proxy.size.width - 5), y: proxy.size.height / 2)
            }
        }
    }
}

private extension Color {
    static let memoryUse = Color(red: 0.92, green: 0.38, blue: 0.95)
}

/// The disks in place, and the way to what fills them.
private struct StorageDetails: View {
    /// Nil in an app without a cleaner.
    let openCleaner: (() -> Void)?
    @State private var volumes: [Volume] = []

    private struct Volume: Identifiable, Sendable {
        let id: URL
        let name: String
        let free, total: Double
    }

    var body: some View {
        VStack(spacing: 7) {
            LargeFiles()
            // One disk is already the page's own figure.
            if volumes.count > 1 {
                ForEach(volumes) { volume in
                    VStack(spacing: 3) {
                        HStack {
                            Text(verbatim: volume.name).font(.system(size: 11, weight: .medium))
                            Spacer(minLength: 8)
                            Text("\(MetricFormat.bytes(volume.free)) libres").font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .lineLimit(1)
                        RangeBar(end: 1 - volume.free / volume.total, colors: [.red, .red])
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let openCleaner {
                Button(action: openCleaner) {
                    HStack {
                        Text("Voir ce qui remplit le disque").font(.system(size: 11, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8).frame(height: 26)
                    .background(.primary.opacity(0.06), in: .rect(cornerRadius: 7, style: .continuous))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .task { volumes = await Self.read() }
    }

    /// A network disk can take seconds to answer.
    @concurrent private nonisolated static func read() async -> [Volume] {
        let keys: Set<URLResourceKey> = [.volumeLocalizedNameKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                         .volumeTotalCapacityKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []).compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), let total = values.volumeTotalCapacity, total > 0 else { return nil }
            // Zero on disks that are not APFS.
            let important = values.volumeAvailableCapacityForImportantUsage ?? 0
            let free = important > 0 ? Double(important) : Double(values.volumeAvailableCapacity ?? 0)
            return Volume(id: url, name: values.volumeLocalizedName ?? url.lastPathComponent, free: free, total: Double(total))
        }
    }
}

/// Activity Monitor's green, yellow and red, in words.
nonisolated enum MemoryPressureLevel: Int32 {
    // The kernel's own values.
    case normal = 1, high = 2, critical = 4

    var title: LocalizedStringResource {
        switch self {
        case .normal: "Normale"
        case .high: "Élevée"
        case .critical: "Critique"
        }
    }

    var color: Color {
        switch self {
        case .normal: .green
        case .high: .yellow
        case .critical: .red
        }
    }
}
