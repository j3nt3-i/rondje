import Foundation
import WatchConnectivity

/// Sends the route of your next workout to Rondje on the Watch, to look at while you run.
/// Only the line of the route goes over, and the workout's name and day.
@MainActor
final class WatchSync: NSObject {
    static let shared = WatchSync()

    private var pending: [String: Any]?

    func start() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// The next workout with a route that is not behind you and that you did not run yet.
    func send(_ events: [TrainingSchedule], done: [String: DoneRun]) {
        let next = events.flatMap(\.workouts)
            .filter { $0.route != nil && !ScheduleDates.isPast($0.date) && done[$0.id] == nil }
            .min { $0.date < $1.date }
        guard let next, let file = next.route, let stored = RouteFiles.stored(file) else {
            pending = ["none": true]
            push()
            return
        }
        // At most about 1500 points: plenty for a map on a wrist, and small to send.
        let points = stored.route.points
        let step = max(1, points.count / 1500)
        var values: [Double] = []
        for i in stride(from: 0, to: points.count, by: step) {
            values.append(points[i].coordinate.latitude)
            values.append(points[i].coordinate.longitude)
        }
        if let last = points.last, (points.count - 1) % step != 0 {
            values.append(last.coordinate.latitude)
            values.append(last.coordinate.longitude)
        }
        pending = [
            "workout": next.name,
            "date": next.date,
            "title": stored.title,
            "coords": values.withUnsafeBufferPointer { Data(buffer: $0) },
        ]
        push()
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
