import CoreLocation

/// One position, asked once from the « Ma position » button, then forgotten: only the rounded place is kept.
final class CurrentPlace: NSObject, CLLocationManagerDelegate {
    enum Failure: Error { case denied, unavailable }

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, any Error>?

    func find() async throws -> WeatherPlace {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        let location = try await withCheckedThrowingContinuation { continuation in
            self.continuation?.resume(throwing: Failure.unavailable)
            self.continuation = continuation
            if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() } else { ask() }
        }
        // Named by the place, not by an outside geocoder that would receive the exact position.
        return WeatherPlace(name: String(localized: "Ma position"), detail: "",
                            latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }

    private func ask() {
        switch manager.authorizationStatus {
        case .notDetermined: break
        case .denied, .restricted: finish(.failure(Failure.denied))
        default: manager.requestLocation()
        }
    }

    private func finish(_ result: Result<CLLocation, any Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }

    // Core Location calls back on the run loop that created the manager, the main one.
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { if continuation != nil { ask() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        MainActor.assumeIsolated { finish(.success(location)) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated { finish(.failure(Failure.unavailable)) }
    }
}
