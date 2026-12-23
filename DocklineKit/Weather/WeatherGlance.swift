import SwiftUI

/// The sky now, or at the hour under the pointer on the widget's line: the sky and its neighbours, then the figures.
struct WeatherGlance: View {
    let weather: WeatherService

    var body: some View {
        if let report = weather.report {
            let hours = report.hours(from: .now, count: 24)
            let index = weather.scrubbed.flatMap { hours.firstIndex(of: $0) }
            let hour = index.flatMap { hours[safe: $0] }
            HStack(spacing: 12) {
                sky(report, hours, index).frame(width: 100)
                Rectangle().fill(.primary.opacity(0.13)).frame(width: 1)
                figures(report, hour)
            }
            .monospacedDigit()
            .frame(height: 104)
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity)
        } else if weather.place == nil {
            DrawerNotice(symbol: "location.magnifyingglass", title: "Choisis ta ville", detail: "Clique encore sur le widget.") {}
        } else if weather.isFailing {
            DrawerNotice(symbol: "wifi.slash", title: "Météo injoignable", detail: "Vérifie ta connexion. Nouvel essai dans quelques minutes.") {}
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func sky(_ report: WeatherReport, _ hours: [WeatherReport.Hour], _ index: Int?) -> some View {
        let hour = index.flatMap { hours[safe: $0] }, code = hour?.code ?? report.code
        return VStack(spacing: 5) {
            WeatherSymbol(code: code, isDay: hour?.isDay ?? report.isDay, size: 26).frame(height: 32)
            Text(verbatim: [hour.map { WeatherReport.clock($0.date, in: report.zone) }, String(localized: WeatherCode.title(code))]
                .compactMap(\.self).joined(separator: " · "))
                .font(.system(size: 9, weight: .semibold)).foregroundStyle(.primary.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.75)
                .frame(height: 11)
            HStack(spacing: 6) {
                // The hour looked at sits in the middle, except at the start.
                ForEach(hours.dropFirst(max((index ?? 0) - 1, 0)).prefix(3)) { neighbour in
                    let isLit = neighbour == (hour ?? hours.first)
                    VStack(spacing: 3) {
                        Text(verbatim: neighbour == hours.first ? String(localized: "Maintenant") : WeatherReport.clock(neighbour.date, in: report.zone))
                            .font(.system(size: 7, weight: isLit ? .bold : .medium)).foregroundStyle(isLit ? .primary : .secondary)
                            .lineLimit(1).frame(height: 9)
                        WeatherSymbol(code: neighbour.code, isDay: neighbour.isDay, size: 9).frame(height: 10)
                        Text(verbatim: WeatherReport.number(neighbour.temperature)).font(.system(size: 8, weight: .bold)).frame(height: 10)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func figures(_ report: WeatherReport, _ hour: WeatherReport.Hour?) -> some View {
        let temperature = hour?.temperature ?? report.temperature, today = report.days(from: .now).first.flatMap { $0.hasSunrise ? $0 : nil }
        let space = MetricFormat.space, unknown = MetricFormat.pending
        // An hour without a figure says so rather than borrowing the present's.
        let humidity = hour == nil ? Double(report.humidity) : hour?.humidity
        let wind = hour == nil ? report.wind : hour?.wind
        let ultraviolet = hour == nil ? report.ultraviolet : hour?.ultraviolet
        return VStack(spacing: 4) {
            figure("thermometer.medium", "Température", WeatherReport.degrees(temperature), tint: Temperature.color(temperature))
            figure("wind", "Vent", wind.map { "\(Int($0.rounded()))\(space)km/h" } ?? unknown)
            figure("humidity.fill", "Humidité", humidity.map { "\(Int($0.rounded()))\(space)%" } ?? unknown)
            figure("sun.max.fill", "Indice UV", ultraviolet.map { "\(Int($0.rounded()))" } ?? unknown)
            figure("sunrise.fill", "Lever", today.map { report.time($0.sunrise) } ?? unknown)
            figure("sunset.fill", "Coucher", today.map { report.time($0.sunset) } ?? unknown)
        }
    }

    private func figure(_ symbol: String, _ title: LocalizedStringResource, _ value: String, tint: Color? = nil) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 9)).foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary)).frame(width: 12)
            Text(verbatim: value).font(.system(size: 10, weight: .bold))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4).frame(height: 14)
        .background((tint ?? .clear).opacity(0.15), in: .rect(cornerRadius: 4, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: value))
        .help(Text(title))
    }
}
