import Foundation

/// A place the owner chose, kept to one decimal: about ten kilometres, enough for a forecast.
public nonisolated struct WeatherPlace: Codable, Equatable, Sendable, Identifiable {
    public let name: String
    /// Region and country, to tell two towns apart.
    let detail: String
    let latitude: Double
    let longitude: Double

    public var id: String { "\(name)\(detail)\(latitude)\(longitude)" }

    init(name: String, detail: String, latitude: Double, longitude: Double) {
        self.name = name
        self.detail = detail
        self.latitude = (latitude * 10).rounded() / 10
        self.longitude = (longitude * 10).rounded() / 10
    }
}

public nonisolated struct WeatherReport: Codable, Equatable, Sendable {
    public struct Hour: Codable, Equatable, Sendable, Identifiable {
        public let date: Date
        public let temperature: Double
        public let code: Int
        public let isDay: Bool
        /// Percent.
        let rain: Int
        // Nil for the hours the service leaves out.
        var humidity, wind, ultraviolet: Double?
        public var id: Date { date }
    }

    public struct Day: Codable, Equatable, Sendable, Identifiable {
        public let date: Date
        public let code: Int
        public let low: Double
        public let high: Double
        let sunrise: Date
        let sunset: Date
        /// Percent; nil when the service leaves it out.
        var rain: Int?
        public var id: Date { date }
        /// The service gives twice the same time where the sun does not rise.
        var hasSunrise: Bool { sunrise < sunset }
    }

    let date: Date
    public let temperature: Double
    let feelsLike: Double
    let humidity: Int
    /// Km/h.
    let wind: Double
    /// Where the wind comes from, in degrees from north.
    let windDirection: Double
    let ultraviolet: Double
    /// Hectopascals at sea level.
    let pressure: Double
    public let code: Int
    public let isDay: Bool
    public let hours: [Hour]
    public let days: [Day]
    /// The place's own zone, for its hours and days.
    let timeZone: String
    public var zone: TimeZone { TimeZone(identifier: timeZone) ?? .current }

    /// Reads a forecast asked with `timeformat=unixtime`.
    static func parse(_ data: Data, date: Date = .now) -> WeatherReport? {
        struct Response: Decodable {
            struct Current: Decodable {
                let temperature_2m, apparent_temperature, wind_speed_10m, relative_humidity_2m: Double
                let wind_direction_10m, pressure_msl: Double
                let uv_index: Double?
                let weather_code, is_day: Int
            }
            struct Hourly: Decodable {
                let time: [Double]
                let temperature_2m: [Double?]
                let weather_code, is_day: [Int?]
                let precipitation_probability: [Double?]
                let relative_humidity_2m, wind_speed_10m, uv_index: [Double?]?
            }
            struct Daily: Decodable {
                let time: [Double]
                let weather_code: [Int?]
                let temperature_2m_max, temperature_2m_min: [Double?]
                let sunrise, sunset: [Double]
                let precipitation_probability_max: [Double?]?
            }
            let timezone: String
            let current: Current
            let hourly: Hourly
            let daily: Daily
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        let hourly = response.hourly, daily = response.daily, current = response.current
        let hours = hourly.time.indices.compactMap { index -> Hour? in
            guard let temperature = hourly.temperature_2m[safe: index] ?? nil else { return nil }
            return Hour(date: Date(timeIntervalSince1970: hourly.time[index]), temperature: temperature,
                        code: (hourly.weather_code[safe: index] ?? nil) ?? 0, isDay: (hourly.is_day[safe: index] ?? nil) != 0,
                        rain: Int((hourly.precipitation_probability[safe: index] ?? nil) ?? 0),
                        humidity: hourly.relative_humidity_2m?[safe: index] ?? nil, wind: hourly.wind_speed_10m?[safe: index] ?? nil,
                        ultraviolet: hourly.uv_index?[safe: index] ?? nil)
        }
        let days = daily.time.indices.compactMap { index -> Day? in
            guard let low = daily.temperature_2m_min[safe: index] ?? nil, let high = daily.temperature_2m_max[safe: index] ?? nil
            else { return nil }
            // Midday: the service gives every day today's offset, so midnight falls on the day before once the clocks have gone back.
            return Day(date: Date(timeIntervalSince1970: daily.time[index] + 43200), code: (daily.weather_code[safe: index] ?? nil) ?? 0,
                       low: low, high: high,
                       sunrise: Date(timeIntervalSince1970: daily.sunrise[safe: index] ?? 0),
                       sunset: Date(timeIntervalSince1970: daily.sunset[safe: index] ?? 0),
                       rain: (daily.precipitation_probability_max?[safe: index] ?? nil).map { Int($0) })
        }
        return WeatherReport(date: date, temperature: current.temperature_2m, feelsLike: current.apparent_temperature,
                             humidity: Int(current.relative_humidity_2m), wind: current.wind_speed_10m,
                             windDirection: current.wind_direction_10m, ultraviolet: current.uv_index ?? 0, pressure: current.pressure_msl,
                             code: current.weather_code,
                             isDay: current.is_day != 0, hours: hours, days: days, timeZone: response.timezone)
    }

    /// « N », « SO »: the eight points of the French compass.
    static func compass(_ degrees: Double) -> String {
        let points = ["N", "NE", "E", "SE", "S", "SO", "O", "NO"]
        return points[(Int((degrees / 45).rounded()) % 8 + 8) % 8]
    }

    /// The hour nearest to a place on a line, from 0 to 1.
    static func hour(at share: Double, in hours: [Hour]) -> Hour? {
        guard !hours.isEmpty else { return nil }
        return hours[Int((min(max(share, 0), 1) * Double(hours.count - 1)).rounded())]
    }

    /// « 15 h », in the place's own time.
    public static func clock(_ date: Date, in zone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return "\(calendar.component(.hour, from: date))\u{A0}h"
    }

    /// « 08:19 », in the place's own time.
    func time(_ date: Date) -> String {
        var style = Date.FormatStyle(locale: MetricFormat.locale).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        style.timeZone = zone
        return date.formatted(style)
    }

    /// « 8 », « 8° », then the « °C » written beside the first.
    static func number(_ value: Double) -> String { "\(Int(value.rounded()))" }
    public static func degrees(_ value: Double) -> String { "\(number(value))°" }
    static let unit = "°C"
    /// « 8 °C ».
    static func celsius(_ value: Double) -> String { "\(number(value))\u{A0}\(unit)" }

    /// The hours still to come, starting with the one under way.
    public func hours(from date: Date, count: Int) -> [Hour] {
        Array(hours.drop { $0.date.addingTimeInterval(3600) <= date }.prefix(count))
    }

    /// Today first: a report read before midnight starts with a day that is over.
    public func days(from date: Date) -> [Day] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let today = calendar.startOfDay(for: date)
        return Array(days.drop { $0.date < today })
    }
}

nonisolated extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// The WMO weather codes Open-Meteo returns.
public nonisolated enum WeatherCode {
    static func symbol(_ code: Int, isDay: Bool) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61, 63, 80, 81: "cloud.rain.fill"
        case 65, 82: "cloud.heavyrain.fill"
        case 66, 67: "cloud.sleet.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    /// Rain, snow or a storm: the days whose chance of it is worth a figure.
    public static func isWet(_ code: Int) -> Bool { code >= 51 }

    public static func title(_ code: Int) -> LocalizedStringResource {
        switch code {
        case 0: "Dégagé"
        case 1: "Plutôt dégagé"
        case 2: "Partiellement nuageux"
        case 3: "Couvert"
        case 45, 48: "Brouillard"
        case 51...55: "Bruine"
        case 56, 57, 66, 67: "Pluie verglaçante"
        case 61, 63, 65: "Pluie"
        case 71...77: "Neige"
        case 80...82: "Averses"
        case 85, 86: "Averses de neige"
        case 95...99: "Orage"
        default: "Variable"
        }
    }
}
