import SwiftUI

/// The activity monitor: every figure in sight on the left, one of them in full on the right with the apps behind it.
/// The app that shows it owns the window.
public struct ActivityView: View {
    private let widgets: DockWidgets
    private let isVisible: Bool
    @State private var query = ""
    @FocusState private var isListFocused: Bool
    @Environment(\.appearsActive) private var appearsActive

    /// `isVisible` false stops every reading: a window behind another shows nothing.
    public init(widgets: DockWidgets, isVisible: Bool = true) { (self.widgets, self.isVisible) = (widgets, isVisible) }

    public var body: some View {
        @Bindable var options = widgets.options
        NavigationSplitView {
            List(StatsPage.windowCases, selection: Binding($options.activityPage)) { page in
                ActivitySidebarRow(monitor: widgets.monitor, page: page, isOnAccent: isListFocused && appearsActive && page == options.activityPage)
            }
            .focused($isListFocused)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            ActivityPage(widgets: widgets, page: options.activityPage, query: query, isVisible: isVisible)
                .navigationTitle(Text(options.activityPage.windowTitle))
        }
        .searchable(text: $query, prompt: Text("Rechercher une app"))
        .task(id: isVisible) { if isVisible { await widgets.monitor.watch(detailed: true) } }
    }
}

extension StatsPage {
    /// The window has room for the whole word.
    var windowTitle: LocalizedStringResource { self == .cpu ? "Processeur" : title }
}

/// Its own view, so that a new sample redraws the rows alone.
private struct ActivitySidebarRow: View {
    let monitor: Monitor
    let page: StatsPage
    /// On the accent colour, which hides the curve's own.
    let isOnAccent: Bool

    var body: some View {
        let sample = monitor.samples.last, field = page.fields[0]
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: page.symbol).font(.system(size: 13, weight: .medium)).frame(width: 18)
                Text(page.windowTitle).fontWeight(.medium)
                Spacer(minLength: 4)
                Text(verbatim: figure(sample)).fontWeight(.bold).monospacedDigit()
            }
            .lineLimit(1)
            LiveGraph(field: field, samples: monitor.paced, seconds: 60, style: .init(color: isOnAccent ? .white : nil),
                      scale: field.isShare ? LiveGraphScale(top: 1) : nil).frame(height: 30)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    private func figure(_ sample: MonitorSample?) -> String {
        // The share of the disk says more than its size, already on the page.
        page == .storage ? sample?.diskUsed.map(MetricFormat.percent) ?? MetricFormat.pending
            : page == .memory ? sample?.figure(for: .memory) ?? MetricFormat.pending : StatsBreakdown(page, sample).figure
    }
}

private struct ActivityPage: View {
    let widgets: DockWidgets
    let page: StatsPage
    let query: String
    let isVisible: Bool

    var body: some View {
        @Bindable var options = widgets.options
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    ActivityHeadline(monitor: widgets.monitor, page: page)
                    Spacer()
                    Picker("Période", selection: $options.activityRange) {
                        Text("Direct").tag(StatsRange?.none)
                        ForEach(StatsRange.allCases) { Text($0.title).tag(Optional($0)) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                ActivityChart(widgets: widgets, page: page, isVisible: isVisible)
                ActivityFigures(monitor: widgets.monitor, page: page)
            }
            .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 14)
            if page == .storage {
                ScrollView {
                    StorageDetails(openCleaner: widgets.openCleaner).environment(\.dockScale, 1.15).padding(.horizontal, 20).padding(.bottom, 20)
                }
            } else {
                ActivityTable(usages: widgets.usages, page: page, query: query).id(page)
            }
        }
        .task(id: [isVisible, page == .network, page == .storage]) {
            if isVisible, page != .storage { await widgets.usages.watch(network: page == .network) }
        }
    }
}

private struct ActivityHeadline: View {
    let monitor: Monitor
    let page: StatsPage

    var body: some View {
        let text = StatsBreakdown(page, monitor.samples.last)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: text.figure).font(.system(size: 30, weight: .bold)).monospacedDigit()
            Text(verbatim: text.detail).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary).monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct ActivityFigures: View {
    let monitor: Monitor
    let page: StatsPage

    var body: some View {
        let sample = monitor.samples.last, breakdown = StatsBreakdown(page, sample)
        HStack(alignment: .top, spacing: 28) {
            VStack(spacing: 10) {
                if !breakdown.shares.isEmpty { BreakdownBar(shares: breakdown.shares, height: 5) }
                BreakdownFigures(items: breakdown.items, columns: 4, design: .default).environment(\.dockScale, 1.2)
            }
            if page == .cpu, let cores = sample?.cores { CoreBars(cores: cores).frame(maxWidth: 300) }
            if page == .memory {
                let level = MemoryPressureLevel.current
                VStack(alignment: .leading, spacing: 3) {
                    Text("Pression").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Circle().fill(level.color).frame(width: 8, height: 8)
                        Text(verbatim: "\(String(localized: level.title)), \(sample?.memoryPressure.map(MetricFormat.percent) ?? MetricFormat.pending)")
                            .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    }
                }
                .fixedSize().frame(width: 170, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// One bar per core, the slow ones apart from the fast ones.
private struct CoreBars: View {
    let cores: [Double]
    private static let height: CGFloat = 34

    var body: some View {
        // A core this Mac does not describe would leave its bar out: they all go together then.
        let known = CoreGroup.all, groups = known.flatMap(\.cores).sorted() == Array(cores.indices) ? known : [CoreGroup(kind: "", cores: Array(cores.indices))]
        HStack(alignment: .top, spacing: 12) {
            ForEach(groups, id: \.kind) { group in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        ForEach(group.cores, id: \.self) { core in
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(0.09))
                                LinearGradient(colors: StatsRecord.Field.cpu.colors, startPoint: .bottom, endPoint: .top)
                                    .mask(alignment: .bottom) { RoundedRectangle(cornerRadius: 3).frame(height: max(3, Self.height * cores[core])) }
                            }
                            .frame(minWidth: 8, maxWidth: 30).frame(height: Self.height)
                        }
                    }
                    Text(group.title).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(group.title))
                .accessibilityValue(Text(verbatim: MetricFormat.percent(group.cores.reduce(0) { $0 + cores[$1] } / Double(max(group.cores.count, 1)))))
            }
        }
    }
}
