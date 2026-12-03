import SwiftUI

// Home: your goal, or a welcome screen when you have none. Rondje trains for one goal at a time.

struct EventsView: View {
    @Environment(ScheduleStore.self) private var store
    @Environment(Router.self) private var router

    /// The new goal being made. One value, not a flag next to a Bool: a sheet built from
    /// isPresented can read a flag set in the same tap before it changed.
    @State private var newGoal: NewGoal?

    private enum NewGoal: Identifiable {
        case real, trial
        var id: Self { self }
    }

    var body: some View {
        @Bindable var router = router
        NavigationStack {
            Group {
            if let goal = store.current {
                EventView(eventName: goal.name, onNewGoal: { newGoal = $0 ? .trial : .real })
                    .id(goal.name)
            } else if let loadError = store.loadError {
                ContentUnavailableView("Lukt niet", systemImage: "exclamationmark.triangle.fill",
                                       description: Text(verbatim: loadError))
            } else {
                EmptyHome { newGoal = .real }
                    .navigationTitle("Rondje")
            }
            }
            // From a reminder or the lock screen: the run, or straight its map.
            .navigationDestination(item: $router.target) { target in
                if let (event, workout) = find(target.workoutID) {
                    WorkoutDetailView(workout: workout, event: event, openMap: target.map)
                } else {
                    ContentUnavailableView("Training bestaat niet meer", systemImage: "figure.run")
                }
            }
        }
        .sheet(item: $newGoal) { NewGoalFlow(trial: $0 == .trial) }
    }

    /// A run of your own goal first: reminders and the lock screen only know those.
    private func find(_ id: String) -> (TrainingSchedule, PlannedWorkout)? {
        for e in store.events.filter({ !$0.isTrial }) + store.events.filter(\.isTrial) {
            if let w = e.workouts.first(where: { $0.id == id }) { return (e, w) }
        }
        return nil
    }
}

// MARK: - Welcome

/// Shown when there are no goals yet: three swipeable pages on what the app does, and one button.
struct EmptyHome: View {
    let onNew: () -> Void
    @State private var page = 0

    private struct Page {
        let title: LocalizedStringKey
        let text: LocalizedStringKey
    }

    private let pages = [
        Page(title: "Waar train je voor?", text: "Kies een doel, zoals een wedstrijd of je eerste 10\u{00A0}km. Rondje telt met je af."),
        Page(title: "Zet er een schema in", text: "Laat je eigen AI, zoals Claude of ChatGPT, een schema maken. Of typ je trainingen zoals je ze zegt."),
        Page(title: "Elke ochtend op je pols", text: "De training van vandaag staat klaar in Workout op je Watch, met hartslagzones."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { i in
                    VStack(spacing: 28) {
                        Spacer(minLength: 0)
                        art(i)
                            .accessibilityHidden(true)
                        VStack(spacing: 10) {
                            Text(pages[i].title)
                                .font(.system(size: 34, weight: .bold))
                            Text(pages[i].text)
                                .foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        Spacer(minLength: 0)
                    }
                    .padding(.bottom, 44)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .interactive))

            Button(action: onNew) {
                Label("Nieuw doel", systemImage: "plus")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.accent, in: Capsule())
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    @ViewBuilder
    private func art(_ i: Int) -> some View {
        switch i {
        case 0: GoalArt()
        case 1: ScheduleArt()
        default: WatchArt()
        }
    }
}
