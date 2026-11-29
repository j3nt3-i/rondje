import SwiftUI
import UIKit

// Home: next workout and all goals (stored as events), or a welcome screen when there are none.

struct EventsView: View {
    @Environment(ScheduleStore.self) private var store
    @Environment(Planner.self) private var planner
    @Environment(HealthLog.self) private var health

    @State private var showNewEvent = false
    @State private var toDelete: TrainingSchedule?

    var body: some View {
        NavigationStack {
            Group {
                if store.events.isEmpty && store.loadError == nil {
                    EmptyHome { showNewEvent = true }
                } else {
                    list
                }
            }
            .navigationTitle("Rondje")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if !store.events.isEmpty {
                    Button {
                        showNewEvent = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.hierarchical)
                    }
                    .accessibilityLabel("Nieuw doel")
                    }
                }
            }
            .sheet(isPresented: $showNewEvent) { NewGoalFlow() }
        }
    }

    private var list: some View {
            List {
                if let loadError = store.loadError {
                    Label(loadError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }

                if let (event, workout) = nextWorkout {
                    Section {
                        NavigationLink {
                            WorkoutDetailView(workout: workout, event: event)
                        } label: {
                            nextCard(workout, event: event)
                        }
                    } header: {
                        bigHeader("Volgende training")
                    }
                }

                // One card per goal, in the goal's colour, like the top of the goal itself.
                ForEach(Array(store.events.enumerated()), id: \.element.name) { i, event in
                    Section {
                        NavigationLink {
                            EventView(eventName: event.name)
                        } label: {
                            eventCard(event)
                        }
                        .listRowBackground(Theme.card)
                        .swipeActions(allowsFullSwipe: false) {
                            // Asks first: a whole goal with all its workouts is a lot to lose by accident.
                            Button("Verwijder", systemImage: "trash") { toDelete = event }
                                .tint(.red)
                        }
                    } header: {
                        if i == 0 { bigHeader("Doelen") }
                    }
                    .listSectionSpacing(.compact)
                }

                if health.canAsk {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Vink je trainingen vanzelf af", systemImage: "checkmark.circle.fill")
                                .font(.headline)
                            Text("Rondje kijkt in Apple Health welke loopjes je hebt gedaan. Rondje leest alleen en slaat niets op.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 16) {
                                Button {
                                    Task { await health.connect() }
                                } label: {
                                    Text("Koppel Apple Health")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 9)
                                        .background(Theme.accent, in: Capsule())
                                }
                                .buttonStyle(.borderless)
                                Button("Niet nu") { withAnimation { health.declined = true } }
                                    .font(.subheadline)
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }

            }
            .alert("\(toDelete?.name ?? String(localized: "Doel")) verwijderen?", isPresented: Binding(
                get: { toDelete != nil },
                set: { if !$0 { toDelete = nil } }
            ), presenting: toDelete) { event in
                Button("Verwijder", role: .destructive) { delete(event) }
                Button("Annuleer", role: .cancel) {}
            } message: { _ in
                Text("Alle trainingen van dit doel gaan weg, ook van je Watch.")
            }
    }

    private func delete(_ event: TrainingSchedule) {
        do {
            try store.deleteEvent(named: event.name)
            Task { await planner.remove(event.workouts, time: event.defaultTime, events: store.events) }
        } catch {
            planner.message = Message(title: String(localized: "Lukt niet"), text: error.localizedDescription)
        }
    }

    // MARK: - Rows

    private var nextWorkout: (TrainingSchedule, PlannedWorkout)? {
        store.events
            .flatMap { e in e.workouts.map { (e, $0) } }
            // Not what is behind you, and not what you already ran today.
            .filter { !ScheduleDates.isPast($0.1.date) && health.done[$0.1.id] == nil }
            .min { $0.1.date < $1.1.date }
    }

    private func nextCard(_ w: PlannedWorkout, event: TrainingSchedule) -> some View {
        let kind = WorkoutKind(w, scheduleName: event.name, raceDate: event.raceDate)
        return HStack(spacing: 14) {
            KindIcon(kind: kind, size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(relativeDay(w.date))
                    .font(.subheadline.bold())
                    .foregroundStyle(kind.color)
                Text(w.name)
                    .font(.system(.title3, design: .rounded).bold())
                Text(WorkoutText.text(for: w, zones: false, separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 6)
    }

    /// A big white section title, like "Activity Rings" in Apple Fitness.
    private func bigHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.title2.bold())
            .foregroundStyle(.white)
            .textCase(nil)
            .padding(.leading, -4)
    }

    /// A goal like a friend in Apple Fitness: its name, big bright numbers and a ring.
    private func eventCard(_ e: TrainingSchedule) -> some View {
        let style = GoalStyle(e)
        let progress = GoalProgress(e, done: health.done, healthConnected: health.asked)
        let race = e.raceDate.flatMap(ScheduleDates.day)
        let days = race.map { ScheduleDates.calendar.dateComponents([.day], from: ScheduleDates.calendar.startOfDay(for: .now), to: $0).day ?? 0 }

        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: style.icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(style.color)
                        .frame(width: 34, height: 34)
                        .background(style.color.opacity(0.18), in: Circle())
                    Text(verbatim: e.name)
                        .font(.title3)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 0) {
                    if progress.total > 0 {
                        bigNumber("\(progress.count)/\(progress.total)",
                                  progress.fromHealth ? String(localized: "trainingen gedaan") : String(localized: "trainingen geweest"))
                    } else {
                        Text("Nog geen trainingen").font(.system(size: 24, weight: .semibold, design: .rounded))
                    }
                    if let days, days >= 0 {
                        switch days {
                        case 0: bigNumber(String(localized: "Vandaag!", comment: "Big on a goal card on race day"), "")
                        case 1: bigNumber("1", String(localized: "dag te gaan", comment: "After a big 1, like 1 DAY TO GO"))
                        default: bigNumber("\(days)", String(localized: "dagen te gaan", comment: "After a big number, like 21 DAYS TO GO"))
                        }
                    }
                }
                .foregroundStyle(style.color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
            if progress.total > 0 {
                GoalRing(share: progress.share, color: style.color)
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: e.name))
        .accessibilityValue(Text(verbatim: [
            progress.total > 0
                ? (progress.fromHealth
                    ? String(localized: "\(progress.count) van \(progress.total) trainingen gedaan", comment: "Hero progress, for VoiceOver")
                    : String(localized: "\(progress.count) van \(progress.total) trainingen geweest", comment: "Hero progress, for VoiceOver"))
                : String(localized: "Nog geen trainingen"),
            race.map { "\(Format.day(e.raceDate ?? "")), \(Format.countdown(to: $0))" },
        ].compactMap { $0 }.joined(separator: ", ")))
    }

    private func relativeDay(_ day: String) -> String {
        guard let date = ScheduleDates.day(day) else { return day }
        let cal = ScheduleDates.calendar
        if cal.isDateInToday(date) { return String(localized: "Vandaag") }
        if cal.isDateInTomorrow(date) { return String(localized: "Morgen") }
        return Format.shortDay(date)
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
                                .font(.system(.largeTitle, design: .rounded).bold())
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
