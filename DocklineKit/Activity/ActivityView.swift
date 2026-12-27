import SwiftUI

/// The activity monitor, as a page of the host's window: one figure at a time, with the apps behind it. The figures are picked in
/// the toolbar, which the page fills.
public struct ActivityView<NetworkExtra: View>: View {
    private let widgets: DockWidgets
    private let isVisible: Bool
    private let networkExtra: NetworkExtra
    @State private var query = ""

    /// `isVisible` false stops every reading: a window behind another shows nothing. `networkExtra` goes under the network's figures.
    public init(widgets: DockWidgets, isVisible: Bool = true, @ViewBuilder networkExtra: () -> NetworkExtra = { EmptyView() }) {
        (self.widgets, self.isVisible, self.networkExtra) = (widgets, isVisible, networkExtra())
    }

    public var body: some View {
        ActivityPage(widgets: widgets, query: query, isVisible: isVisible, networkExtra: networkExtra)
            .environment(\.followsFigures, isVisible)
            .toolbar {
                // Alone in reading the page: the whole bar would be laid out again during the slide.
                ToolbarItem(placement: .principal) { ActivityTabs(options: widgets.options) }
            }
            .searchable(text: $query, prompt: Text("Rechercher une app"))
            .task(id: isVisible) { if isVisible { await widgets.monitor.watch(detailed: true) } }
    }
}

private struct ActivityTabs: View {
    @Bindable var options: DockWidgetOptions

    var body: some View {
        Picker("Mesure", selection: $options.activityPage) { ForEach(StatsPage.windowCases) { Text($0.windowTitle).tag($0) } }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
    }
}

extension StatsPage {
    /// The window has room for the whole word.
    var windowTitle: LocalizedStringResource { self == .cpu ? "Processeur" : title }
}

private struct ActivityPage<NetworkExtra: View>: View {
    let widgets: DockWidgets
    let query: String
    let isVisible: Bool
    let networkExtra: NetworkExtra
    /// The page whose list shows. It follows once the tabs have slid: sorting or building the table would freeze them half way.
    @State private var listed: StatsPage?

    var body: some View {
        @Bindable var options = widgets.options
        let page = options.activityPage, list = listed ?? page
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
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
                if page == .network { networkExtra }
            }
            .padding(.horizontal, 32).padding(.bottom, 14)
            Group {
                if list == .storage {
                    ScrollView {
                        StorageDetails(openCleaner: widgets.openCleaner).environment(\.dockScale, 1.2).padding(.horizontal, 32).padding(.bottom, 28)
                    }
                } else {
                    ActivityTable(usages: widgets.usages, page: list, query: query).padding(.horizontal, 14).id(list == .network)
                }
            }
            // Another page's kind of list never shows under this one's figures.
            .opacity([.network, .storage].contains { ($0 == page) != ($0 == list) } ? 0 : 1)
        }
        .task(id: page) {
            if listed != nil { try? await Task.sleep(for: .milliseconds(250)) }
            if !Task.isCancelled { listed = page }
        }
        .task(id: [isVisible, list == .network, list == .storage]) {
            if isVisible, list != .storage { await widgets.usages.watch(network: list == .network) }
        }
    }
}

private struct ActivityHeadline: View {
    let monitor: Monitor
    let page: StatsPage
    @Environment(\.followsFigures) private var followsFigures

    var body: some View {
        let text = StatsBreakdown(page, monitor.samples(followed: followsFigures).last)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: text.figure).font(.system(size: 34, weight: .bold)).monospacedDigit()
            Text(verbatim: text.detail).font(.title3).foregroundStyle(.secondary).monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct ActivityFigures: View {
    let monitor: Monitor
    let page: StatsPage
    @Environment(\.followsFigures) private var followsFigures

    var body: some View {
        let sample = monitor.samples(followed: followsFigures).last, breakdown = StatsBreakdown(page, sample)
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
