import SwiftUI

/// Every measure at a glance, for the host's first page: the processor large, the others beside it. A click opens the monitor on it.
public struct ActivityOverview: View {
    private let widgets: DockWidgets
    private let isVisible: Bool
    private let open: () -> Void
    @State private var period = StatsPeriod()

    public init(widgets: DockWidgets, isVisible: Bool = true, open: @escaping () -> Void) {
        (self.widgets, self.isVisible, self.open) = (widgets, isVisible, open)
    }

    public var body: some View {
        HStack(spacing: 14) {
            tile(.cpu)
            VStack(spacing: 14) { tile(.memory); tile(.network) }
            VStack(spacing: 14) { tile(.gpu); tile(.storage) }
        }
        .frame(height: 306)
        .environment(\.followsFigures, isVisible)
        .task(id: isVisible) { if isVisible { await widgets.monitor.watch(detailed: true) } }
        .task(id: isVisible) { if isVisible { await widgets.history.follow(.hour) { period = $0 } } }
    }

    private func tile(_ page: StatsPage) -> some View {
        Button {
            widgets.options.activityPage = page
            open()
        } label: {
            OverviewTile(monitor: widgets.monitor, page: page, records: widgets.isRecording ? period.records : [])
        }
        .buttonStyle(.plain)
    }
}

extension EnvironmentValues {
    /// False in a window nobody can see.
    @Entry public var followsFigures = true
}

private struct OverviewTile: View {
    let monitor: Monitor
    let page: StatsPage
    let records: [StatsRecord]
    @Environment(\.followsFigures) private var followsFigures

    var body: some View {
        let sample = monitor.samples(followed: followsFigures).last, isLarge = page == .cpu
        VStack(alignment: .leading, spacing: 4) {
            Label { Text(page.windowTitle) } icon: { Image(systemName: page.symbol) }
                .font(.body.weight(.semibold)).foregroundStyle(.primary.opacity(0.72))
            if isLarge {
                figure(sample, 38)
                graph
            } else {
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 12) {
                    figure(sample, 24)
                    if page != .storage { graph.frame(height: 54) }
                }
                if page == .storage { RangeBar(end: sample?.diskUsed ?? 0, colors: [.gray, .gray], height: 8) }
            }
        }
        .lineLimit(1)
        .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 24, style: .continuous))
        .contentShape(.rect(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func figure(_ sample: MonitorSample?, _ size: CGFloat) -> some View {
        Text(verbatim: text(sample)).font(.system(size: size, weight: .bold)).monospacedDigit().minimumScaleFactor(0.7).layoutPriority(1)
    }

    private func text(_ sample: MonitorSample?) -> String {
        guard let sample else { return MetricFormat.pending }
        switch page {
        case .memory: return sample.figure(for: .memory)
        case .storage: return sample.disk.map { String(localized: "\(MetricFormat.bytes($0.free)) libres") } ?? MetricFormat.pending
        case .network: return sample.network.map { MetricFormat.rate($0.down) } ?? MetricFormat.pending
        default: return StatsBreakdown(page, sample).figure
        }
    }

    /// The last hour of use, or the last minute while nothing is recorded.
    @ViewBuilder private var graph: some View {
        let field = page.fields[0]
        if records.count > 1 {
            GradientGraph(field, among: [field], records: records, range: .hour, glows: true, scale: ActivityChart.scale([field], records.compactMap { $0[field] }), lineWidth: 2.2)
                .equatable().accessibilityHidden(true)
        } else {
            LiveGraph(field: field, samples: monitor.paced(followed: followsFigures), seconds: 60, style: .init(lineWidth: 2.2, dot: 6), scale: field.isShare ? LiveGraphScale(top: 1) : nil)
        }
    }
}

#Preview {
    ActivityOverview(widgets: DockWidgets(monitor: Monitor(), historyFolder: .temporaryDirectory)) {}.padding().frame(width: 860)
}
