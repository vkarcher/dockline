import SwiftUI

/// Every figure at once, each over its last seconds. The one in the widget is lit; a click picks another.
struct StatsGlance: View {
    let monitor: Monitor
    let options: DockWidgetOptions

    private static let rows: [[StatsRecord.Field]] = [[.cpu, .memory, .disk, .gpu], [.read, .write, .down, .up]]

    var body: some View {
        VStack(spacing: 5) {
            ForEach(Self.rows, id: \.self) { row in
                HStack(spacing: 3.5) {
                    ForEach(row, id: \.self) { field in
                        Button { options.graphed = field } label: { tile(field) }.buttonStyle(.plain)
                            .accessibilityAddTraits(field == options.graphed ? .isSelected : [])
                            .help(Text("Afficher \(String(localized: field.title)) dans le widget"))
                    }
                }
            }
        }
        .padding(DockWidgetMetrics.drawerPadding)
        .frame(maxHeight: .infinity)
    }

    private func tile(_ field: StatsRecord.Field) -> some View {
        let figure = monitor.paced.last?.figure(of: field)
        let isGraphed = field == options.graphed, color = field.colors.last ?? .accentColor
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3.5) {
                Image(systemName: field.symbol).font(.system(size: 8, weight: .medium)).frame(width: 9)
                Text(field.shortTitle).font(.system(size: 8.5, weight: .semibold))
            }
            .foregroundStyle(isGraphed ? AnyShapeStyle(color) : AnyShapeStyle(.secondary))
            .frame(height: 11).padding(.leading, 0.5)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(verbatim: figure?.number ?? MetricFormat.pending).font(.system(size: 12.5, weight: .bold)).monospacedDigit()
                Text(verbatim: figure?.unit ?? "").font(.system(size: 7.5, weight: .medium)).foregroundStyle(.secondary)
            }
            .frame(height: 15).padding(.top, 0.5)
            LiveGraph(field: field, samples: monitor.paced, seconds: options.graphSeconds, style: .init(hasBaseline: true)).padding(.top, 2)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 4).padding(.top, 2.5).padding(.bottom, 1.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isGraphed ? AnyShapeStyle(color.opacity(0.14)) : AnyShapeStyle(.primary.opacity(0.09)), in: shape)
        .overlay { if isGraphed { shape.strokeBorder(color.opacity(0.65), lineWidth: 1) } }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The first page of the full drawer: each figure beside a wide graph.
struct StatsOverview: View {
    let monitor: Monitor
    let seconds: Int
    let open: (StatsPage) -> Void

    var body: some View {
        let sample = monitor.paced.last
        VStack(spacing: 0) {
            row(.cpu, .cpu, String(localized: "\(ProcessInfo.processInfo.activeProcessorCount) cœurs"))
            row(.memory, .memory, sample?.memory.map { String(localized: "sur \(MetricFormat.gibibytes($0.total)) Go") })
            row(.disk, .storage, sample?.disk.map { String(localized: "\(MetricFormat.bytes($0.free)) libres") })
            row(.gpu, nil, String(localized: "Graphismes"))
            row(.read, .storage, MetricFormat.operations(sample?.diskOperations?.read))
            row(.write, .storage, MetricFormat.operations(sample?.diskOperations?.write))
            row(.down, .network, String(localized: "Réception"))
            row(.up, .network, String(localized: "Envoi"))
        }
    }

    private func row(_ field: StatsRecord.Field, _ page: StatsPage?, _ detail: String?) -> some View {
        let figure = monitor.paced.last?.figure(of: field)
        return Button { if let page { open(page) } } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(field.shortTitle).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                        Text(verbatim: figure?.number ?? MetricFormat.pending).font(.system(size: 15, weight: .bold)).monospacedDigit()
                        Text(verbatim: figure?.unit ?? "").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
                    }
                    Text(verbatim: detail ?? "").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(width: 75, alignment: .leading)
                LiveGraph(field: field, samples: monitor.paced, seconds: seconds, style: .init(lineWidth: 1.7, dot: 4.5, hasMarks: true)).frame(height: 48)
            }
            .frame(height: 58)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
