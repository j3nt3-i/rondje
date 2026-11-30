import CoreLocation
import Observation

/// Your position and which way your Watch points, while the map is open, to follow you.
/// Shown only, never stored.
@MainActor
@Observable
final class WatchLocation: NSObject {
    private(set) var location: CLLocation?
    /// True when you said no to sharing your location with Rondje.
    private(set) var denied = false
    /// Which way your Watch points, in degrees from north, when it has a compass.
    private(set) var compass: Double?
    private let manager = CLLocationManager()

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 3
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            // A few degrees at a time, so the map does not shiver while you stand.
            manager.headingFilter = 4
            manager.startUpdatingHeading()
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }
}

extension WatchLocation: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Skip fixes that are rough or old, so the map does not jump.
        guard let last = locations.last, last.horizontalAccuracy >= 0, last.horizontalAccuracy < 100,
              -last.timestamp.timeIntervalSinceNow < 10 else { return }
        Task { @MainActor in self.location = last }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in self.compass = value }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways { manager.startUpdatingLocation() }
        let denied = status == .denied || status == .restricted
        Task { @MainActor in self.denied = denied }
    }
}
