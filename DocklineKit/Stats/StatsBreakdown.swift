import SwiftUI

/// What one page says of the last sample: the headline, the stacked bar and the figures under it.
struct StatsBreakdown {
    struct Item {
        let color: Color
        /// In place of the dot.
        var symbol: String?
        let title: LocalizedStringResource
        let value: String
        var detail: String?
    }

    var figure = MetricFormat.pending
    var detail = ""
    var trailing = ""
    /// Drawn one over the other, so the longest comes first.
    var shares: [(end: Double, color: Color)] = []
    var items: [Item] = []

    init(_ page: StatsPage, _ sample: MonitorSample?) {
        let pending = MetricFormat.pending
        switch page {
        case .overview: break
        case .cpu:
            figure = sample?.cpu.map(MetricFormat.percent) ?? pending
            detail = String(localized: "de charge")
            trailing = String(localized: "\(ProcessInfo.processInfo.activeProcessorCount) cœurs")
            shares = [(sample?.cpu ?? 0, .orange), (sample?.cpuSplit?.user ?? 0, .cyan)]
            items = [.init(color: .cyan, title: "Utilisateur", value: sample?.cpuSplit.map { MetricFormat.percent($0.user) } ?? pending),
                     .init(color: .orange, title: "Système", value: sample?.cpuSplit.map { MetricFormat.percent($0.system) } ?? pending),
                     .init(color: .gray, title: "Inactif", value: sample?.cpu.map { MetricFormat.percent(1 - $0) } ?? pending)]
        case .gpu:
            let color = StatsRecord.Field.gpu.tint
            figure = sample?.gpu.map(MetricFormat.percent) ?? pending
            detail = String(localized: "de charge")
            shares = [(sample?.gpu ?? 0, color)]
            items = [.init(color: color, title: "Occupé", value: figure),
                     .init(color: .gray, title: "Inactif", value: sample?.gpu.map { MetricFormat.percent(1 - $0) } ?? pending)]
        case .memory:
            let used = sample?.memoryUsed ?? 0, cached = (sample?.cachedMemory ?? 0) / (sample?.memory?.total ?? 1)
            // What is neither in use nor kept for files.
            let free = sample?.memory.map { max($0.total - $0.used - (sample?.cachedMemory ?? 0), 0) }
            figure = Self.memory(sample?.memory?.used)
            detail = sample?.memory.map { String(localized: "sur \(MetricFormat.gibibytes($0.total)) Go") } ?? ""
            shares = [(min(used + cached, 1), .blue), (used, .memoryUse)]
            items = [.init(color: .memoryUse, title: "Utilisé", value: Self.memory(sample?.memory?.used)),
                     .init(color: .blue, title: "En cache", value: Self.memory(sample?.cachedMemory)),
                     .init(color: .green, title: "Libre", value: Self.memory(free))]
        case .storage:
            let used = sample?.disk.map { $0.total - $0.free }, activity = sample?.diskActivity, count = sample?.diskOperations
            figure = Self.disk(used)
            detail = sample?.disk.map { String(localized: "sur \(Self.disk($0.total))") } ?? ""
            trailing = sample?.diskUsed.map(MetricFormat.percent) ?? ""
            shares = [(sample?.diskUsed ?? 0, .red)]
            items = [.init(color: .red, title: "Utilisé", value: Self.disk(used)),
                     .init(color: .green, title: "Libre", value: Self.disk(sample?.disk?.free)),
                     .init(color: StatsRecord.Field.read.tint, symbol: "arrow.down", title: "Lecture", value: activity.map { MetricFormat.rate($0.read) } ?? pending,
                           detail: MetricFormat.operations(count?.read)),
                     .init(color: StatsRecord.Field.write.tint, symbol: "arrow.up", title: "Écriture", value: activity.map { MetricFormat.rate($0.write) } ?? pending,
                           detail: MetricFormat.operations(count?.write))]
        case .network:
            figure = sample?.network.map { "↓ \(MetricFormat.rate($0.down))" } ?? pending
            detail = sample?.network.map { "↑ \(MetricFormat.rate($0.up))" } ?? ""
            items = [.init(color: StatsRecord.Field.down.tint, title: "Réception", value: sample?.network.map { MetricFormat.rate($0.down) } ?? pending),
                     .init(color: StatsRecord.Field.up.tint, title: "Envoi", value: sample?.network.map { MetricFormat.rate($0.up) } ?? pending)]
        }
    }

    private static func memory(_ bytes: Double?) -> String {
        bytes.map { "\(MetricFormat.number($0 / 1_073_741_824, decimals: 2))\(MetricFormat.space)Go" } ?? MetricFormat.pending
    }

    private static func disk(_ bytes: Double?) -> String {
        guard let bytes else { return MetricFormat.pending }
        return bytes >= 1e12 ? "\(MetricFormat.number(bytes / 1e12, decimals: 2))\(MetricFormat.space)To"
            : "\(MetricFormat.number(bytes / 1e9, decimals: 2))\(MetricFormat.space)Go"
    }
}

private extension Color {
    static let memoryUse = Color(red: 0.92, green: 0.38, blue: 0.95)
}

/// The figure of a page, with what it is out of and a last word at the end of the line.
struct BreakdownHeadline: View {
    let text: StatsBreakdown

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: text.figure).font(.system(size: 18, weight: .bold)).monospacedDigit()
            Text(verbatim: text.detail).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(verbatim: text.trailing).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(.secondary)
        }
        .lineLimit(1).accessibilityElement(children: .combine)
    }
}

/// The stacked bar and its figures, as the drawer and the window both show them.
struct BreakdownBar: View {
    let shares: [(end: Double, color: Color)]
    var height: CGFloat = 3

    var body: some View {
        ZStack {
            ForEach(Array(shares.enumerated()), id: \.offset) { index, share in
                RangeBar(end: share.end, colors: [share.color, share.color], height: height, hasTrack: index == 0)
            }
        }
    }
}

struct BreakdownFigures: View {
    let items: [StatsBreakdown.Item]
    let columns: Int
    var design = Font.Design.monospaced

    var body: some View {
        Grid(alignment: .top, horizontalSpacing: 0, verticalSpacing: 8) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(start..<min(start + columns, items.count), id: \.self) { index in
                        let item = items[index]
                        LegendFigure(color: item.color, symbol: item.symbol, title: item.title, value: item.value, detail: item.detail, design: design)
                    }
                }
            }
        }
    }
}
