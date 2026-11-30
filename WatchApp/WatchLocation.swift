import CoreLocation
import Observation

/// Your position while the map is open, to follow you. Shown only, never stored.
@MainActor
@Observable
final class WatchLocation: NSObject {
    private(set) var location: CLLocation?
    /// True when you said no to sharing your location with Rondje.
    private(set) var denied = false
    private let manager = CLLocationManager()

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 3
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
    }
}

extension WatchLocation: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Skip fixes that are rough or old, so the map does not jump.
        guard let last = locations.last, last.horizontalAccuracy >= 0, last.horizontalAccuracy < 100,
              -last.timestamp.timeIntervalSinceNow < 10 else { return }
        Task { @MainActor in self.location = last }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways { manager.startUpdatingLocation() }
        let denied = status == .denied || status == .restricted
        Task { @MainActor in self.denied = denied }
    }
}
