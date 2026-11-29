import CoreLocation
import Foundation
import Observation
import WatchConnectivity

/// Receives the route of your next workout from Rondje on the iPhone, and keeps the last one,
/// so the map also opens without the iPhone nearby.
@MainActor
@Observable
final class RouteReceiver: NSObject {
    struct Route: Equatable {
        var workout: String
        var date: Date?
        var title: String
        var coordinates: [CLLocationCoordinate2D]

        static func == (a: Route, b: Route) -> Bool {
            a.workout == b.workout && a.date == b.date && a.title == b.title && a.coordinates.count == b.coordinates.count
                && a.coordinates.first?.latitude == b.coordinates.first?.latitude
        }
    }

    private(set) var route: Route?
    private static let savedKey = "lastRoute"

    override init() {
        super.init()
        if let saved = UserDefaults.standard.dictionary(forKey: Self.savedKey) { apply(saved, save: false) }
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// The iPhone sends: workout, date ("yyyy-MM-dd"), title, and coords as pairs of Doubles.
    private func apply(_ context: [String: Any], save: Bool) {
        if context["none"] as? Bool == true {
            route = nil
        } else if let data = context["coords"] as? Data, let workout = context["workout"] as? String {
            let values = data.withUnsafeBytes { Array($0.bindMemory(to: Double.self)) }
            let coords = stride(from: 0, to: values.count - 1, by: 2).map {
                CLLocationCoordinate2D(latitude: values[$0], longitude: values[$0 + 1])
            }
            guard coords.count >= 2 else { return }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            route = Route(workout: workout, date: (context["date"] as? String).flatMap(f.date),
                          title: context["title"] as? String ?? workout, coordinates: coords)
        } else {
            return
        }
        if save { UserDefaults.standard.set(context, forKey: Self.savedKey) }
    }
}

extension RouteReceiver: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        guard !context.isEmpty else { return }
        Task { @MainActor in self.apply(context, save: true) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Task { @MainActor in self.apply(context, save: true) }
    }
}
