import SwiftUI

/// Compact: the symbol over its figure. Full: the figure and two others, with the graph on a Dock tall enough for it.
struct StatsWidget: View {
    let monitor: Monitor
    let options: DockWidgetOptions
    let isCompact: Bool
    @Environment(\.dockScale) private var scale

    var body: some View {
        let latest = monitor.paced.last, field = options.graphed
        GeometryReader { proxy in
            Group {
                if isCompact {
                    VStack(spacing: 2 * scale) {
                        symbol(field, size: 14).symbolVariant(.fill)
                        Text(verbatim: compact(latest?.figure(of: field))).dockFont(12, .bold).monospacedDigit()
                            .minimumScaleFactor(0.6).padding(.horizontal, 3 * scale)
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                    full(field, latest, isTall: proxy.size.height >= 54).frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
        }
    }

    private func full(_ field: StatsRecord.Field, _ latest: MonitorSample?, isTall: Bool) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 1 * scale) {
                symbol(field, size: 12).symbolVariant(.fill).frame(height: 13 * scale)
                if options.showsLabel { Text(field.shortTitle).dockFont(7, .bold).fixedSize() }
            }
            .frame(width: 28 * scale).padding(.leading, 10 * scale)
            symbol(field, size: 14).frame(width: 26 * scale).padding(.leading, 5 * scale)
            column(field, latest, isTall: isTall)
                .padding(.leading, 5 * scale).padding(.vertical, isTall ? 6 * scale : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.trailing, 14 * scale)
    }

    /// The graph takes its room from the figures: they are written for a taller Dock than without it.
    private func column(_ field: StatsRecord.Field, _ latest: MonitorSample?, isTall: Bool) -> some View {
        let scale = isTall ? self.scale * DockBarSize.reference / 60 : self.scale
        return VStack(alignment: .leading, spacing: 4 * scale) {
            HStack(alignment: .firstTextBaseline, spacing: 9 * scale) {
                Text(verbatim: latest?.text(of: field) ?? MetricFormat.pending).dockFont(13, .bold).monospacedDigit()
                Text(verbatim: others(latest, than: field)).dockFont(9.5, .medium).foregroundStyle(.secondary).monospacedDigit()
            }
            if isTall { graphs(field, latest, scale) }
        }
        .environment(\.dockScale, scale)
    }

    private func graphs(_ field: StatsRecord.Field, _ latest: MonitorSample?, _ scale: CGFloat) -> some View {
        let second = options.secondGraphed.flatMap { $0 == field ? nil : $0 }, style = LiveGraph.Style(lineWidth: 1.4 * scale, dot: 3.5 * scale)
        return VStack(spacing: 1 * scale) {
            HStack(spacing: 8 * scale) {
                LiveGraph(field: field, samples: monitor.paced, seconds: options.graphSeconds, style: style)
                if let second { LiveGraph(field: second, samples: monitor.paced, seconds: options.graphSeconds, style: style) }
            }
            HStack {
                Text(verbatim: "\(options.graphSeconds)s")
                Spacer()
                if let second {
                    Text(verbatim: "\(String(localized: second.shortTitle)) \(latest?.text(of: second) ?? MetricFormat.pending)")
                } else {
                    Text("Maint.")
                }
            }
            .dockFont(7.5, .medium).foregroundStyle(.secondary)
        }
    }

    private func symbol(_ field: StatsRecord.Field, size: CGFloat) -> some View {
        Image(systemName: field.symbol).dockFont(size, .medium)
            .foregroundStyle(LinearGradient(colors: field.colors.reversed(), startPoint: .top, endPoint: .bottom))
    }

    /// « 22,4 », « 31 % »: a rate keeps only its number, as nothing longer fits.
    private func compact(_ figure: (number: String, unit: String)?) -> String {
        guard let figure else { return MetricFormat.pending }
        return figure.unit == "%" ? "\(figure.number)\(MetricFormat.space)%" : figure.number
    }

    private func others(_ latest: MonitorSample?, than field: StatsRecord.Field) -> String {
        [StatsRecord.Field.cpu, .memory, .disk].filter { $0 != field }.prefix(2)
            .map { "\(String(localized: $0.shortTitle)) \(latest?.value(of: $0).map(MetricFormat.percent) ?? MetricFormat.pending)" }.joined(separator: " · ")
    }
}
