import SwiftUI

/// One figure in full: where it stands, what it is made of, and its history.
struct StatsDetail: View {
    let widgets: DockWidgets
    let page: StatsPage
    @State private var period = StatsPeriod()

    var body: some View {
        @Bindable var options = widgets.options
        let sample = widgets.monitor.paced.last, breakdown = StatsBreakdown(page, sample)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                headline(breakdown, sample)
                if !breakdown.shares.isEmpty { BreakdownBar(shares: breakdown.shares) }
                BreakdownFigures(items: breakdown.items, columns: page == .storage ? 2 : max(breakdown.items.count, 1))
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
        .task(id: options.historyRange) { await widgets.history.follow(options.historyRange) { period = $0 } }
    }

    private func headline(_ text: StatsBreakdown, _ sample: MonitorSample?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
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
        let level = MemoryPressureLevel.current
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
}

/// Where a night was cut out of the hour.
struct SleepMarks: View {
    let period: StatsPeriod
    let minutes: UInt32
    var moon: CGFloat = 7

    var body: some View {
        GeometryReader { proxy in
            let end = period.records.last?.minute ?? 0
            ForEach(period.sleeps, id: \.minute) { sleep in
                let x = proxy.size.width * (1 - (Double(end) - Double(sleep.minute) + 0.5) / Double(minutes))
                VStack(spacing: 2) {
                    Rectangle().fill(.primary.opacity(0.22)).frame(width: 1).allowsHitTesting(false)
                    // The moon alone answers the pointer: the line runs over the chart, which reads it too.
                    Image(systemName: "moon.fill").font(.system(size: moon)).foregroundStyle(.secondary)
                        .padding(3).contentShape(.rect).padding(-3)
                        .help(Text("Mac en veille ou éteint"))
                        .accessibilityLabel(Text("Mac en veille ou éteint"))
                }
                .frame(width: 10, height: proxy.size.height)
                .position(x: min(max(x, 5), proxy.size.width - 5), y: proxy.size.height / 2)
            }
        }
    }
}

/// The disks in place, and the way to what fills them.
struct StorageDetails: View {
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
                            Text(verbatim: volume.name).dockFont(11, .medium)
                            Spacer(minLength: 8)
                            Text("\(MetricFormat.bytes(volume.free)) libres").dockFont(10).foregroundStyle(.secondary).monospacedDigit()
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
                        Text("Voir ce qui remplit le disque").dockFont(11, .medium)
                        Spacer()
                        Image(systemName: "chevron.right").dockFont(9, .semibold).foregroundStyle(.secondary)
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

    @MainActor static var current: MemoryPressureLevel { SystemSampler.memoryPressureLevel().flatMap(MemoryPressureLevel.init(rawValue:)) ?? .normal }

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
