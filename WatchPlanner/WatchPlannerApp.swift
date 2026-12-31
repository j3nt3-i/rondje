import SwiftUI

@main
struct WatchPlannerApp: App {
    @State private var store = ScheduleStore()
    @State private var planner = Planner()
    @State private var health = HealthLog()
    @State private var reminders = Reminders.shared
    @State private var router = Router.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Before launching ends, so a tap on a reminder that opened the app is not missed.
        Reminders.shared.start()
        // Rondje was closed while its map was open, maybe during a run: straight back to it.
        if let map = MapMemory.recent {
            Router.shared.target = Router.Target(workoutID: map.workoutID, map: true, follow: map.following)
        }
    }

    var body: some Scene {
        WindowGroup {
            EventsView()
                .environment(store)
                .environment(planner)
                .environment(health)
                .environment(reminders)
                .environment(router)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                // Here, so the message also shows while an event or workout is open.
                .alert(item: $planner.message) { m in Alert(title: Text(m.title), message: Text(m.text)) }
                .task(id: store.events) { await planner.refresh(store.events, tidy: store.loadError == nil) }
                .task(id: store.events) { await health.refresh(store.events) }
                // The route of your next workout goes to Rondje on the Watch.
                .task { WatchSync.shared.start() }
                .onChange(of: store.events, initial: true) {
                    WatchSync.shared.send(store.events, done: health.done)
                    reminders.update(store.events, done: health.done)
                }
                .onChange(of: health.done) {
                    WatchSync.shared.send(store.events, done: health.done)
                    reminders.update(store.events, done: health.done)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        // Maybe you allowed reminders in Settings meanwhile.
                        reminders.becameActive()
                        Task { await planner.refresh(store.events, tidy: store.loadError == nil) }
                        // You may just be back from a run.
                        Task { await health.refresh(store.events) }
                    }
                }
        }
    }
}
