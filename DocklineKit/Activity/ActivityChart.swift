import SwiftUI

/// The large chart: a scale on its right, the time under it, and what the pointer is on.
struct ActivityChart: View {
    let widgets: DockWidgets
    let page: StatsPage
    let isVisible: Bool
    @State private var period = StatsPeriod()

    private static let height: CGFloat = 170

    var body: some View {
        let range = widgets.options.activityRange
        Group {
            if let range {
                if period.records.count < 2 { waiting } else { history(range) }
            } else {
                LiveChart(monitor: widgets.monitor, page: page, height: Self.height)
            }
        }
        .task(id: [range, isVisible] as [AnyHashable]) {
            guard isVisible, let range else { return }
            await widgets.history.follow(range) { period = $0 }
        }
    }

    private var waiting: some View {
        Group {
            if widgets.isRecording { Text("L’historique se remplit minute par minute.") } else { Text("L’historique se remplit quand le widget Mesures est dans le Dock.") }
        }
        .foregroundStyle(.secondary).frame(maxWidth: .infinity).frame(height: Self.height + 18)
    }

    private func history(_ range: StatsRange) -> some View {
        let scale = Self.scale(page.fields, period.records.flatMap { record in page.fields.compactMap { record[$0] } })
        return ChartFrame(page: page, scale: scale, height: Self.height, times: times(range), values: period.records.compactMap { $0[page.fields[0]] }) {
            ForEach(page.fields.reversed(), id: \.self) { field in
                GradientGraph(field, among: page.fields, records: period.records, range: range, glows: field == page.fields.first, scale: scale, lineWidth: 2)
                    .equatable().opacity(field == page.fields.first ? 1 : 0.75)
            }
            ChartPointer(period: period, page: page, range: range, scale: scale)
        }
    }

    /// A round figure above the highest one, so the scale reads easily.
    static func scale(_ fields: [StatsRecord.Field], _ values: [Double]) -> LiveGraphScale {
        let highest = values.max() ?? 0
        if fields[0].isShare { return LiveGraphScale(top: [0.2, 0.5].first { highest <= $0 * 0.96 } ?? 1) }
        let power = pow(10, floor(log10(max(highest, 10_000))))
        return LiveGraphScale(top: [1, 2, 5].map { $0 * power }.first { highest <= $0 } ?? 10 * power)
    }

    private func times(_ range: StatsRange) -> [String] {
        guard let end = period.records.last?.minute else { return [] }
        let last = Date(timeIntervalSince1970: Double(end) * 60)
        // Nothing is recorded while the widget is away: the curve then ends in the past.
        let isCurrent = Date.now.timeIntervalSince(last) < Double(max(range.minutes / 60, 5)) * 60
        let now = isCurrent ? String(localized: "Maintenant") : last.formatted(Date.FormatStyle(locale: MetricFormat.locale).day().month(.abbreviated).hour().minute())
        guard range != .hour else { return [String(localized: "1 h d’utilisation"), now] }
        return (0..<4).map { quarter in
            Self.time(Date(timeIntervalSince1970: (Double(end) - Double(range.minutes) * Double(4 - quarter) / 4) * 60), range, isShort: true)
        } + [now]
    }

    static func time(_ date: Date, _ range: StatsRange, isShort: Bool = false) -> String {
        let style = Date.FormatStyle(locale: MetricFormat.locale)
        switch range {
        case .hour, .day: return date.formatted(style.hour().minute())
        case .week, .month: return date.formatted(isShort ? style.weekday(.abbreviated).day() : style.weekday(.abbreviated).day().hour().minute())
        }
    }
}

/// Redrawn at each sample, alone.
private struct LiveChart: View {
    let monitor: Monitor
    let page: StatsPage
    let height: CGFloat
    @Environment(\.followsFigures) private var followsFigures

    var body: some View {
        // Before the window opened they came further apart: the oldest are long out of sight.
        let samples = monitor.samples(followed: followsFigures), seen = samples.filter { $0.date.timeIntervalSinceNow > -60 }
        let scale = ActivityChart.scale(page.fields, seen.flatMap { sample in page.fields.compactMap { sample.value(of: $0) } })
        ChartFrame(page: page, scale: scale, height: height, times: [String(localized: "1 min"), String(localized: "Maintenant")], values: seen.compactMap { $0.value(of: page.fields[0]) }) {
            ForEach(page.fields.reversed(), id: \.self) { field in
                LiveGraph(field: field, samples: samples, seconds: 60, style: .init(lineWidth: 2, dot: 6), scale: scale)
                    .opacity(field == page.fields.first ? 1 : 0.75)
            }
        }
    }
}

private struct ChartFrame<Content: View>: View {
    let page: StatsPage
    let scale: LiveGraphScale
    let height: CGFloat
    let times: [String]
    /// Of the main curve, for VoiceOver.
    let values: [Double]
    @ViewBuilder let content: Content

    var body: some View {
        let field = page.fields[0], width: CGFloat = field.isShare ? 36 : 62
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                ZStack {
                    VStack(spacing: 0) {
                        ForEach(0..<3) { line in
                            if line > 0 { Spacer(minLength: 0) }
                            Rectangle().fill(.primary.opacity(line == 2 ? 0.18 : 0.08)).frame(height: 1)
                        }
                    }
                    // Under the value the pointer shows.
                    if page.fields.count > 1 { names.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).allowsHitTesting(false) }
                    content
                }
                .frame(height: height)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: field.text(scale.high))
                    Spacer(minLength: 0)
                    Text(verbatim: field.text(scale.high / 2))
                    Spacer(minLength: 0)
                    Text(verbatim: "0")
                }
                // The middle of each figure on its line.
                .frame(width: width, height: height + 12, alignment: .leading).padding(.vertical, -6)
            }
            HStack {
                ForEach(Array(times.enumerated()), id: \.offset) { index, time in
                    if index > 0 { Spacer(minLength: 0) }
                    Text(verbatim: time)
                }
            }
            .padding(.trailing, width + 8)
        }
        .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Courbe : \(String(localized: page.windowTitle))"))
        .accessibilityValue(values.isEmpty ? Text(verbatim: "") : Text("\(field.text(values.last ?? 0)), maximum \(field.text(values.max() ?? 0))"))
    }

    /// Two curves need their names.
    private var names: some View {
        HStack(spacing: 12) {
            ForEach(page.fields, id: \.self) { field in
                HStack(spacing: 5) {
                    Capsule().fill(LinearGradient(colors: field.colors, startPoint: .leading, endPoint: .trailing)).frame(width: 14, height: 3)
                    Text(field.title)
                }
            }
        }
        .padding(.top, 6)
    }
}

/// The figure and the moment under the pointer. Its own view: the curves stay still while it moves.
private struct ChartPointer: View {
    let period: StatsPeriod
    let page: StatsPage
    let range: StatsRange
    let scale: LiveGraphScale
    @State private var x: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            Color.clear.contentShape(.rect)
                .onContinuousHover { phase in
                    if case .active(let point) = phase { x = point.x } else { x = nil }
                }
            // Over the surface, so the moon keeps its tooltip, and under the value.
            SleepMarks(period: period, minutes: range.minutes, moon: 9).padding(.bottom, 3)
            if let x, let record = record(at: x / proxy.size.width) { mark(record, proxy.size) } else if let last = period.records.last { dots(last, proxy.size) }
        }
    }

    /// Nothing over a hole: the closest record would be from another moment.
    private func record(at share: Double) -> StatsRecord? {
        guard let end = period.records.last?.minute else { return nil }
        let minute = Double(end) - (1 - share) * Double(range.minutes)
        let closest = period.records.min { abs(Double($0.minute) - minute) < abs(Double($1.minute) - minute) }
        return closest.flatMap { abs(Double($0.minute) - minute) <= Double(max(range.minutes / 120, 1)) * 1.5 ? $0 : nil }
    }

    private func position(_ record: StatsRecord, _ size: CGSize) -> CGFloat {
        size.width * (1 - Double((period.records.last?.minute ?? 0) - record.minute) / Double(range.minutes))
    }

    private func dots(_ record: StatsRecord, _ size: CGSize) -> some View {
        ForEach(page.fields, id: \.self) { field in
            if let value = record[field] {
                let height = min(scale.height(value), 1), colors = field.colors
                // The curve's own colour at that height.
                Circle().fill(colors[min(Int(height * Double(colors.count)), colors.count - 1)]).stroke(.background, lineWidth: 1.5).frame(width: 8, height: 8)
                    .offset(x: position(record, size) - 4, y: 2 + (1 - height) * (size.height - 4) - 4)
            }
        }
        .allowsHitTesting(false)
    }

    private func mark(_ record: StatsRecord, _ size: CGSize) -> some View {
        let x = position(record, size), isLate = x > size.width * 0.75
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.primary.opacity(0.35)).frame(width: 1).offset(x: x)
            dots(record, size)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(page.fields, id: \.self) { field in
                    if let value = record[field] {
                        Text(verbatim: page.fields.count > 1 ? "\(String(localized: field.title)) \(field.text(value))" : field.text(value))
                            .font(.system(size: page.fields.count > 1 ? 11 : 13, weight: .bold)).foregroundStyle(.primary)
                    }
                }
                Text(verbatim: ActivityChart.time(period.date(of: record.minute), range)).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .monospacedDigit().fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 6)
            .glassEffect(.regular, in: .rect(cornerRadius: 10))
            .frame(width: size.width, alignment: isLate ? .trailing : .leading)
            .offset(x: isLate ? x - size.width - 10 : x + 10, y: 6)
        }
        .allowsHitTesting(false)
    }
}
