import SwiftUI

struct WeatherNow: View {
    let report: WeatherReport
    let place: String

    var body: some View {
        let days = report.days(from: .now), week = WeekRange(days)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                MediaTile { WeatherSymbol(code: report.code, isDay: report.isDay, size: 14) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(WeatherCode.title(report.code)).font(.system(size: 13, weight: .semibold))
                    Text("Ressenti \(WeatherReport.celsius(report.feelsLike)) · \(place)").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: WeatherReport.number(report.temperature)).font(.system(size: 18, weight: .bold))
                    Text(verbatim: WeatherReport.unit).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            .frame(height: 30)
            if let today = days.first {
                HStack(spacing: 9) {
                    Text("Aujourd’hui").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                    Text("Min \(WeatherReport.number(today.low))").foregroundStyle(.secondary)
                    ForecastBar(start: week.share(today.low), end: week.share(today.high))
                    Text("Max \(WeatherReport.number(today.high))").fontWeight(.semibold)
                }
                .font(.system(size: 11, weight: .medium))
                .frame(height: 14).padding(.top, 13).padding(.bottom, 7)
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    WeatherFigure(symbol: "humidity.fill", value: "\(report.humidity)\(MetricFormat.space)%", title: "Humidité")
                    WeatherFigure(symbol: "wind", value: "\(Int(report.wind.rounded()))\(MetricFormat.space)km/h", title: "Vent")
                    WeatherFigure(symbol: "safari", value: WeatherReport.compass(report.windDirection), title: "Direction")
                }
                GridRow {
                    WeatherFigure(symbol: "sun.max.fill", value: "\(Int(report.ultraviolet.rounded()))", title: "Indice UV")
                    WeatherFigure(symbol: "gauge.with.dots.needle.50percent", value: "\(Int(report.pressure.rounded()))", title: "Pression")
                    sun(days.first)
                }
            }
            Spacer(minLength: 0)
            WeatherAttribution().padding(.bottom, 9)
        }
        .monospacedDigit()
        .padding(.horizontal, MediaMetrics.rowInset + MediaMetrics.rowPadding)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// Whichever comes next.
    private func sun(_ day: WeatherReport.Day?) -> some View {
        let today = day.flatMap { $0.hasSunrise ? $0 : nil }
        let isRising = today.map { $0.sunrise > .now } ?? false
        let moment = isRising ? today?.sunrise : today?.sunset
        return WeatherFigure(symbol: isRising ? "sunrise.fill" : "sunset.fill", value: moment.map(report.time) ?? MetricFormat.pending, title: isRising ? "Lever" : "Coucher")
    }
}

struct WeatherHours: View {
    let report: WeatherReport

    var body: some View {
        MediaList {
            ForEach(Array(report.hours(from: .now, count: 24).enumerated()), id: \.element.id) { index, hour in
                MediaRow(title: index == 0 ? String(localized: "Maintenant") : WeatherReport.clock(hour.date, in: report.zone), isLit: index == 0) {
                    MediaTile { WeatherSymbol(code: hour.code, isDay: hour.isDay, size: 14) }
                } detail: {
                    RainChance { Text("\(hour.rain) % de précipitations") }
                } trailing: {
                    WeatherSymbol(code: hour.code, isDay: hour.isDay, size: 13).frame(width: 24).accessibilityHidden(true)
                    Text(verbatim: WeatherReport.celsius(hour.temperature)).font(.system(size: 16, weight: .bold)).monospacedDigit()
                        .frame(minWidth: 39, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            WeatherAttribution().padding(.top, 6)
        }
    }
}

struct WeatherDays: View {
    let report: WeatherReport

    var body: some View {
        let days = report.days(from: .now), week = WeekRange(days)
        var style = Date.FormatStyle(locale: MetricFormat.locale).weekday(.abbreviated)
        style.timeZone = report.zone
        return MediaList {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                MediaRow(title: index == 0 ? String(localized: "Aujourd’hui") : day.date.formatted(style), isLit: index == 0) {
                    MediaTile { WeatherSymbol(code: day.code, isDay: true, size: 14) }.accessibilityHidden(day.rain == nil || !WeatherCode.isWet(day.code))
                } detail: {
                    if let rain = day.rain, WeatherCode.isWet(day.code) {
                        RainChance(spacing: 2.5) { Text(verbatim: "\(rain)\(MetricFormat.space)%").fontWeight(.semibold) }.foregroundStyle(.cyan)
                    } else {
                        Text(WeatherCode.title(day.code))
                    }
                } trailing: {
                    HStack(spacing: 6) {
                        Text(verbatim: WeatherReport.number(day.low)).foregroundStyle(.secondary).frame(width: 24, alignment: .trailing)
                        ForecastBar(start: week.share(day.low), end: week.share(day.high)).frame(width: 62)
                        Text(verbatim: WeatherReport.number(day.high)).frame(width: 24, alignment: .leading)
                    }
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
            WeatherAttribution().padding(.top, 6)
        }
    }
}

/// Where a temperature stands between the week's coldest and warmest.
private struct WeekRange {
    let low, span: Double

    init(_ days: [WeatherReport.Day]) {
        low = days.map(\.low).min() ?? 0
        span = max((days.map(\.high).max() ?? 1) - low, 1)
    }

    func share(_ temperature: Double) -> Double { (temperature - low) / span }
}

/// A day's stretch of the week's temperatures; each runs through the same colours.
private struct ForecastBar: View {
    let start, end: Double

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(.primary.opacity(0.09))
            Capsule().fill(LinearGradient(colors: [.cyan, .yellow, .orange], startPoint: .leading, endPoint: .trailing))
                .frame(width: max(proxy.size.width * (end - start), 3)).offset(x: proxy.size.width * start)
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

private struct RainChance<Label: View>: View {
    var spacing: CGFloat = 3.5
    @ViewBuilder let label: Label

    var body: some View {
        HStack(spacing: spacing) {
            Image(systemName: "drop.fill").font(.system(size: 7)).accessibilityHidden(true)
            label
        }
        // « 100 % » beside « -10 °C » still fits.
        .minimumScaleFactor(0.8)
    }
}

private struct WeatherFigure: View {
    let symbol: String
    let value: String
    let title: LocalizedStringResource

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 14)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: value).font(.system(size: 11, weight: .bold)).monospacedDigit()
                Text(title).font(.system(size: 8)).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity).frame(height: 31)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
