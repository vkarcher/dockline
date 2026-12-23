import SwiftUI

/// Compact: the sky over the temperature. Full: the place, and the next twelve hours as a line.
struct WeatherWidget: View {
    let weather: WeatherService
    let isCompact: Bool
    @Environment(\.dockScale) private var scale

    var body: some View {
        if let report = weather.report, let place = weather.place {
            if isCompact {
                VStack(spacing: 3 * scale) {
                    WeatherSymbol(code: report.code, isDay: report.isDay, size: 15 * scale).frame(height: 14 * scale)
                    Text(verbatim: WeatherReport.number(report.temperature)).dockFont(12, .bold).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            } else {
                HStack(spacing: 8 * scale) {
                    WeatherSymbol(code: report.code, isDay: report.isDay, size: 15 * scale).frame(width: 32 * scale, height: 32 * scale)
                        .background(.primary.opacity(0.12), in: .rect(cornerRadius: 8 * scale, style: .continuous))
                    VStack(alignment: .leading, spacing: 1 * scale) {
                        HStack(alignment: .firstTextBaseline, spacing: 5 * scale) {
                            Text(verbatim: WeatherReport.number(report.temperature)).dockFont(16, .bold).monospacedDigit()
                            Text(verbatim: WeatherReport.unit).dockFont(10).foregroundStyle(.secondary)
                            Text(WeatherCode.title(report.code)).dockFont(10).foregroundStyle(.secondary)
                        }
                        Text(verbatim: place.name).dockFont(10).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .frame(width: 96 * scale, alignment: .leading)
                    HourlyLine(hours: report.hours(from: .now, count: 12), zone: report.zone, weather: weather)
                }
                .padding(.leading, 8 * scale).padding(.trailing, 14 * scale)
                .accessibilityElement(children: .combine)
            }
        } else if weather.place == nil {
            WidgetNotice(symbol: "location.magnifyingglass", text: "Choisis ta ville", isCompact: isCompact)
        } else if weather.isFailing {
            WidgetNotice(symbol: "wifi.slash", text: "Météo injoignable", isCompact: isCompact)
        } else {
            WidgetNotice(symbol: "cloud", text: "Météo…", isCompact: isCompact)
        }
    }
}

/// The hours to come as a line, the first and the warmest marked on it, or the one under the pointer.
private struct HourlyLine: View {
    let hours: [WeatherReport.Hour]
    let zone: TimeZone
    let weather: WeatherService
    @Environment(\.dockScale) private var scale

    var body: some View {
        let values = hours.map(\.temperature)
        let low = values.min() ?? 0, span = max((values.max() ?? 0) - low, 1)
        let points = hours.indices.map { GradientGraph.Point(x: Double($0) / Double(max(hours.count - 1, 1)), y: (values[$0] - low) / span) }
        let lineTop = 9 * scale, lineHeight = 20 * scale, axis = 34 * scale
        GeometryReader { proxy in
            let width = proxy.size.width
            let place = { (index: Int) in
                // The line keeps 2 pt of its height above and below itself, at any size.
                CGPoint(x: width * points[index].x, y: lineTop + 2 + (1 - (points[index].y ?? 0)) * (lineHeight - 4))
            }
            GradientGraph(points: points, colors: Temperature.colors(from: low, to: low + span), lineWidth: 1.5 * scale).equatable()
                .frame(height: lineHeight).padding(.top, lineTop)
            if let warmest = values.indices.max(by: { values[$0] < values[$1] }) {
                dot(values[0]).position(place(0))
                dot(values[warmest]).position(place(warmest))
                if let hour = weather.scrubbed, let index = hours.firstIndex(of: hour) {
                    let point = place(index)
                    Rectangle().fill(.primary.opacity(0.4)).frame(width: 1, height: max(axis - point.y, 0)).position(x: point.x, y: (point.y + axis) / 2)
                    dot(values[index]).position(point)
                    HStack(spacing: 6 * scale) {
                        Text(verbatim: WeatherReport.clock(hour.date, in: zone)).foregroundStyle(.secondary).frame(width: 26 * scale, alignment: .trailing)
                        Text(verbatim: WeatherReport.degrees(hour.temperature)).frame(width: 26 * scale, alignment: .leading)
                    }
                    .position(x: min(max(point.x, 26 * scale), width - 18 * scale), y: min(point.y + 11 * scale, 29 * scale))
                } else {
                    let first = place(0), top = place(warmest)
                    // Under the line at its top, above it at its start.
                    Text(verbatim: WeatherReport.degrees(values[0])).position(x: 11 * scale, y: first.y + (first.y > 19 * scale ? -9 : 9) * scale)
                    if warmest > 2 {
                        Text(verbatim: WeatherReport.degrees(values[warmest])).position(x: min(top.x, width - 9 * scale), y: top.y + 9 * scale)
                    }
                }
            }
            HStack {
                Text("Maint.")
                Spacer()
                if let last = hours.last { Text(verbatim: WeatherReport.clock(last.date, in: zone)) }
            }
            .foregroundStyle(.secondary).position(x: width / 2, y: 38 * scale)
        }
        .dockFont(8, .semibold).monospacedDigit().lineLimit(1).fixedSize(horizontal: false, vertical: false)
        .contentShape(.rect)
        .overlay { GeometryReader { proxy in pointer(width: proxy.size.width) } }
    }

    private func dot(_ temperature: Double) -> some View { Circle().fill(Temperature.color(temperature)).frame(width: 4 * scale, height: 4 * scale) }

    /// The hour under the pointer, on the line and in the open glance.
    private func pointer(width: CGFloat) -> some View {
        Color.clear.contentShape(.rect)
            .onContinuousHover { phase in
                let hour: WeatherReport.Hour? = if case .active(let point) = phase { WeatherReport.hour(at: point.x / max(width, 1), in: hours) } else { nil }
                if weather.scrubbed != hour { weather.scrubbed = hour }
            }
            .onDisappear { weather.scrubbed = nil }
    }
}
