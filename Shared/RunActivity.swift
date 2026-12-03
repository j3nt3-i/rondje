import ActivityKit
import Foundation

// Today's run on the lock screen, shared by the app (which starts it) and the widget (which draws it).

struct RunActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Apple Health shows the run as done.
        var done = false
    }

    let workoutID: String
    let name: String
    /// The steps in short, like "10 min inlopen · 5x 3 min hard".
    let summary: String
    /// SF Symbol of the kind of run.
    let icon: String
    /// The kind's colour: easy, intervals, hills or race.
    let tint: String
    let hasRoute: Bool

    /// Opens the workout in Rondje, or straight on its map.
    static func url(workout id: String, map: Bool) -> URL {
        var c = URLComponents()
        c.scheme = "rondje"
        c.host = "workout"
        c.queryItems = [URLQueryItem(name: "id", value: id)] + (map ? [URLQueryItem(name: "map", value: "1")] : [])
        return c.url ?? URL(string: "rondje://")!
    }
}
