import Foundation
import WatchConnectivity

/// Sends your coming workouts that have a route to Rondje on the Watch, to look at while you run.
/// Only the lines of the routes go over, and each workout's name, day and route name.
@MainActor
final class WatchSync: NSObject {
    static let shared = WatchSync()

    private var pending: [String: Any]?
    private var lastEvents: [TrainingSchedule] = []
    private var lastDone: [String: DoneRun] = [:]

    /// At most this many workouts, and points per route: plenty for a wrist, and small enough to send.
    private static let maxWorkouts = 8
    private static let maxPoints = 600

    func start() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Again with what was sent last, for example after a route got a new name.
    func resend() {
        send(lastEvents, done: lastDone)
    }

    /// Workouts with a route that are not behind you and that you did not run yet, the next first.
    /// A goal you are only trying out stays off the Watch.
    func send(_ events: [TrainingSchedule], done: [String: DoneRun]) {
        lastEvents = events
        lastDone = done
        let coming = events.filter { !$0.isTrial }.flatMap(\.workouts)
            .filter { $0.route != nil && !ScheduleDates.isPast($0.date) && done[$0.id] == nil }
            .sorted { $0.date < $1.date }
            .prefix(Self.maxWorkouts)
        var lines: [String: Data] = [:]
        var items: [[String: Any]] = []
        for w in coming {
            guard let file = w.route, let stored = RouteFiles.stored(file) else { continue }
            // A route used by several workouts goes over once.
            if lines[file] == nil { lines[file] = Self.line(stored.route) }
            items.append(["id": w.id, "workout": w.name, "date": w.date, "route": file, "title": stored.title])
        }
        pending = ["workouts": items, "routes": lines]
        push()
    }

    /// The route as pairs of 32-bit floats, at most maxPoints of them, always with the last point.
    private static func line(_ route: GPXRoute) -> Data {
        let points = route.points
        let step = max(1, Int((Double(points.count) / Double(maxPoints)).rounded(.up)))
        var values: [Float32] = []
        for i in stride(from: 0, to: points.count, by: step) {
            values.append(Float32(points[i].coordinate.latitude))
            values.append(Float32(points[i].coordinate.longitude))
        }
        if let last = points.last, (points.count - 1) % step != 0 {
            values.append(Float32(last.coordinate.latitude))
            values.append(Float32(last.coordinate.longitude))
        }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    private func push() {
        let s = WCSession.default
        guard let pending, s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        try? s.updateApplicationContext(pending)
    }
}

extension WatchSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.push() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.push() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
