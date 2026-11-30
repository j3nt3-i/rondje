import CoreLocation
import Foundation
import Observation
import WatchConnectivity

/// Receives your coming workouts that have a route from Rondje on the iPhone, and keeps the last ones,
/// so the map also opens without the iPhone nearby. The next one shows unless you pick another.
@MainActor
@Observable
final class RouteReceiver: NSObject {
    struct Route: Identifiable, Equatable {
        /// The workout's id on the iPhone: its date and name.
        var id: String
        var workout: String
        var date: Date?
        var title: String
        var coordinates: [CLLocationCoordinate2D]

        static func == (a: Route, b: Route) -> Bool {
            a.id == b.id && a.title == b.title && a.coordinates.count == b.coordinates.count
                && a.coordinates.first?.latitude == b.coordinates.first?.latitude
        }
    }

    /// Coming workouts with a route, the next first.
    private(set) var routes: [Route] = []
    /// The workout you picked in the list. Nil: the next one.
    private(set) var pickedID: String? = UserDefaults.standard.string(forKey: RouteReceiver.pickedKey)

    /// What the map shows: your pick while it is still coming, otherwise the next workout.
    var route: Route? { routes.first { $0.id == pickedID } ?? routes.first }

    private static let savedKey = "lastRoutes"
    private static let pickedKey = "pickedWorkout"

    override init() {
        super.init()
        if let saved = UserDefaults.standard.dictionary(forKey: Self.savedKey) { apply(saved, save: false) }
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func pick(_ id: String?) {
        pickedID = id
        UserDefaults.standard.set(id, forKey: Self.pickedKey)
    }

    /// The iPhone sends "workouts" (id, workout, date "yyyy-MM-dd", route, title) and "routes":
    /// per route file its line, as pairs of 32-bit floats.
    private func apply(_ context: [String: Any], save: Bool) {
        guard let items = context["workouts"] as? [[String: Any]],
              let lines = context["routes"] as? [String: Data] else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        var coords: [String: [CLLocationCoordinate2D]] = [:]
        for (file, data) in lines {
            let values = data.withUnsafeBytes { Array($0.bindMemory(to: Float32.self)) }
            coords[file] = stride(from: 0, to: values.count - 1, by: 2).map {
                CLLocationCoordinate2D(latitude: Double(values[$0]), longitude: Double(values[$0 + 1]))
            }
        }
        routes = items.compactMap { item in
            guard let id = item["id"] as? String, let workout = item["workout"] as? String,
                  let file = item["route"] as? String, let line = coords[file], line.count >= 2 else { return nil }
            return Route(id: id, workout: workout, date: (item["date"] as? String).flatMap(f.date),
                         title: item["title"] as? String ?? workout, coordinates: line)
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
