import SwiftUI

// Rondje on the Watch: only the route of your next workout on a map, with you on it.
// You run in Apple's Workout app as usual and open Rondje when you want to see the way.

@main
struct RondjeWatchApp: App {
    @State private var receiver = RouteReceiver()

    var body: some Scene {
        WindowGroup {
            // No app-wide lime: like on the iPhone, only the follow button lights up while it follows you.
            RouteWatchView()
                .environment(receiver)
        }
    }
}

enum WatchTheme {
    static let lime = Color(red: 0.66, green: 1.0, blue: 0.0)
}
