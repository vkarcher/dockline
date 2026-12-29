import CoreLocation
import Observation

/// Open-Meteo: free, without a key. Only the rounded coordinates, or the city being looked up, leave the Mac.
@Observable
public final class WeatherService {
    public private(set) var report: WeatherReport?
    /// The last attempt failed; a report stays on screen until it is too old to pass for now.
    public private(set) var isFailing = false
    public private(set) var place: WeatherPlace? = UserDefaults.standard.data(forKey: placeKey)
        .flatMap { try? JSONDecoder().decode(WeatherPlace.self, from: $0) }
    /// The cities kept at hand, the current one among them, in the order they were added.
    private(set) var places: [WeatherPlace] = UserDefaults.standard.data(forKey: placesKey)
        .flatMap { try? JSONDecoder().decode([WeatherPlace].self, from: $0) } ?? []
    /// The hour under the pointer on the widget's line, which the glance then describes.
    var scrubbed: WeatherReport.Hour?
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var isShown = false
    private static let placeKey = "dockWidgets.weather.place"
    private static let placesKey = "dockWidgets.weather.places"
    private static let maxAge: TimeInterval = 30 * 60
    private static let retryDelay: TimeInterval = 60
    private static let staleAge: TimeInterval = 2 * 3600

    #if DEBUG
    func show(_ report: WeatherReport, at place: WeatherPlace) {
        self.report = report
        self.place = place
        places = [place]
    }
    #endif

    func choose(_ place: WeatherPlace) {
        // A city chosen before the list existed joins it too.
        keep(places + [self.place, place].compactMap { $0 })
        guard place != self.place else { return }
        self.place = place
        UserDefaults.standard.set(try? JSONEncoder().encode(place), forKey: Self.placeKey)
        report = nil
        isFailing = false
        restart()
    }

    /// The current city stays: the widget always has one once chosen.
    func remove(_ place: WeatherPlace) {
        guard place != self.place else { return }
        keep(places.filter { $0 != place })
    }

    private func keep(_ places: [WeatherPlace]) {
        var seen: Set<String> = []
        self.places = places.filter { seen.insert($0.id).inserted }
        UserDefaults.standard.set(try? JSONEncoder().encode(self.places), forKey: Self.placesKey)
    }

    /// Fetches only while the widget can be seen, and at most every half hour.
    func setShown(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        restart()
    }

    func stop() {
        setShown(false)
        report = nil
    }

    private func restart() {
        refresh?.cancel()
        refresh = nil
        guard isShown, let place else { return }
        refresh = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let age = report.map { -$0.date.timeIntervalSinceNow } ?? .infinity
                // After a night, yesterday's weather would pass for today's until the answer comes.
                if age > Self.staleAge { report = nil }
                if age >= Self.maxAge { await fetch(place) }
                let wait = isFailing ? Self.retryDelay : Self.maxAge - (report.map { -$0.date.timeIntervalSinceNow } ?? 0)
                do { try await Task.sleep(for: .seconds(max(wait, 60)), tolerance: .seconds(60)) } catch { return }
            }
        }
    }

    private func fetch(_ place: WeatherPlace) async {
        let data = await Self.get("https://api.open-meteo.com/v1/forecast", [
            "latitude": String(place.latitude), "longitude": String(place.longitude), "timezone": "auto", "timeformat": "unixtime",
            "current": "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_direction_10m,uv_index,pressure_msl,weather_code,is_day",
            "hourly": "temperature_2m,weather_code,is_day,precipitation_probability,relative_humidity_2m,wind_speed_10m,uv_index",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max",
        ])
        guard !Task.isCancelled else { return }
        if let report = data.flatMap({ WeatherReport.parse($0) }) {
            self.report = report
            isFailing = false
        } else {
            isFailing = true
            if let report, -report.date.timeIntervalSinceNow > Self.staleAge { self.report = nil }
        }
    }

    /// Nil when the service cannot be reached, empty when no town has that name.
    static func places(named name: String) async -> [WeatherPlace]? {
        struct Response: Decodable {
            struct Place: Decodable {
                let name: String
                let admin1, country: String?
                let latitude, longitude: Double
            }
            let results: [Place]?
        }
        guard let data = await get("https://geocoding-api.open-meteo.com/v1/search",
                                   ["name": name, "count": "5", "language": "fr", "format": "json"]),
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        return (response.results ?? []).map {
            WeatherPlace(name: $0.name, detail: [$0.admin1, $0.country].compactMap(\.self).joined(separator: ", "),
                         latitude: $0.latitude, longitude: $0.longitude)
        }
    }

    @concurrent private nonisolated static func get(_ address: String, _ query: [String: String]) async -> Data? {
        guard var url = URL(string: address) else { return nil }
        url.append(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
        // Ephemeral: no cookie and no cache on disk.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: URLRequest(url: url, timeoutInterval: 15)),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
