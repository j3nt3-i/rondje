import SwiftUI
import UIKit

// One event: its workouts grouped by week.

struct EventView: View {
    @State private var eventName: String

    init(eventName: String) {
        _eventName = State(initialValue: eventName)
    }

    @Environment(ScheduleStore.self) private var store
    @Environment(Planner.self) private var planner
    @Environment(HealthLog.self) private var health
    @Environment(\.dismiss) private var dismiss

    @State private var showAdd = false
    @State private var showEdit = false
    @State private var showEditSchedule = false
    @State private var confirmDelete = false
    @State private var message: Message?
    /// True while the hero is under the buttons: they take the goal's colour then.
    @State private var heroOnTop = true

    var body: some View {
        Group {
            if let event = store.event(named: eventName) {
                content(event)
            } else {
                ContentUnavailableView("Doel bestaat niet meer", systemImage: "flag.slash")
            }
        }
        // The name stands big in the hero; the bar stays empty but the back button still says it.
        .navigationTitle(eventName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text(verbatim: "") }
        }
        .alert(item: $message) { m in Alert(title: Text(m.title), message: Text(m.text)) }
    }

    private func content(_ event: TrainingSchedule) -> some View {
        List {
            // A header, not a row: rows get rounded corners, a header can run to the screen edges.
            Section {
            } header: {
                GoalHero(event: event, progress: GoalProgress(event, done: health.done, healthConnected: health.asked))
                    .textCase(nil)
                    .listRowInsets(EdgeInsets())
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY > 110 } action: { heroOnTop = $0 }
            }
            if event.workouts.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 44))
                        .foregroundStyle(Theme.accent)
                    Text("Nog geen trainingen")
                        .font(.title3.bold())
                    Text("Plak een schema, bijvoorbeeld van je eigen AI, of voeg zelf een training toe.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        showEditSchedule = true
                    } label: {
                        Label("Plak een schema", systemImage: "doc.on.clipboard")
                            .font(.headline)
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button("Training toevoegen", systemImage: "plus") { showAdd = true }
                        .font(.subheadline.bold())
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .listRowBackground(Color.clear)
            }
            ForEach(weeks(event.workouts), id: \.start) { week in
                Section {
                    ForEach(week.workouts) { w in
                        NavigationLink {
                            WorkoutDetailView(workout: w, event: event)
                        } label: {
                            WorkoutRow(
                                workout: w,
                                kind: WorkoutKind(w, scheduleName: event.name, raceDate: event.raceDate),
                                isPast: ScheduleDates.isPast(w.date),
                                onWatch: planner.onWatchIDs.contains(w.id),
                                custom: planner.customIDs.contains(w.id),
                                done: health.done[w.id]
                            )
                        }
                        .swipeActions {
                            Button("Verwijder", systemImage: "trash", role: .destructive) {
                                delete(w, from: event)
                            }
                            if planner.onWatchIDs.contains(w.id) {
                                Button("Van Watch", systemImage: "applewatch.slash") {
                                    Task { await planner.remove([w], time: event.defaultTime, events: store.events) }
                                }
                                .tint(.gray)
                            } else if !ScheduleDates.isPast(w.date) {
                                Button("Op Watch", systemImage: "applewatch") {
                                    Task { await planner.put([w], time: event.defaultTime, title: String(localized: "Toegevoegd", comment: "Alert title: added to the Watch"), events: store.events) }
                                }
                                .tint(Theme.accent)
                            }
                        }
                    }
                } header: {
                    weekHeader(week, event: event)
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button("Zet alles op Watch", systemImage: "applewatch") {
                        Task { await planner.put(event.workouts, time: event.defaultTime, title: String(localized: "\(event.name) toegevoegd", comment: "Alert title, the goal name"), events: store.events) }
                    }
                    .disabled(event.workouts.allSatisfy { ScheduleDates.isPast($0.date) || planner.onWatchIDs.contains($0.id) })
                    Button("Wijzig schema", systemImage: "list.bullet.rectangle") { showEditSchedule = true }
                    Button("Wijzig naam en datum", systemImage: "pencil") { showEdit = true }
                    Button("Kopieer als tekst", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = WorkoutText.programText(for: event)
                        message = Message(title: String(localized: "Gekopieerd"),
                                          text: String(localized: "Het hele schema staat op je klembord. Handig om aan je eigen AI te geven om het aan te passen."))
                    }
                    if health.canConnect {
                        Button("Koppel Apple Health", systemImage: "heart") {
                            Task { await health.connect() }
                        }
                    }
                    Button("Verwijder doel", systemImage: "trash", role: .destructive) {
                        confirmDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                Button("Training toevoegen", systemImage: "plus") { showAdd = true }
            }
        }
        // The goal's own colour while the hero is behind the buttons; lime once it scrolled away.
        .tint(heroOnTop ? GoalStyle(event).color : Theme.accent)

        .sheet(isPresented: $showEditSchedule) {
            EditScheduleView(event: event)
        }
        .sheet(isPresented: $showEdit) {
            EditEventView(original: event) { newName in eventName = newName }
        }
        .sheet(isPresented: $showAdd) {
            AddWorkoutView(
                existingIDs: Set(event.workouts.map(\.id)),
                busyDays: Dictionary(grouping: store.events.flatMap(\.workouts), by: \.date).mapValues { $0.map(\.name) }
            ) { workout, planNow in
                add(workout, to: event, planNow: planNow)
            }
        }
        .alert("\(event.name) verwijderen?", isPresented: $confirmDelete) {
            Button("Verwijder", role: .destructive) { deleteEvent(event) }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text("Alle trainingen van dit doel gaan weg, ook van je Watch.")
        }
    }

    // MARK: - Week header

    private func weekHeader(_ week: Week, event: TrainingSchedule) -> some View {
        Text("Week van \(Format.dayMonth(week.start))")
    }

    // MARK: - Actions

    private func add(_ workout: PlannedWorkout, to event: TrainingSchedule, planNow: Bool) {
        do {
            try store.add(workout, to: event.name)
            if planNow {
                Task { await planner.put([workout], time: event.defaultTime, title: String(localized: "Op je Watch gezet"), events: store.events) }
            }
        } catch {
            message = Message(title: String(localized: "Lukt niet"), text: error.localizedDescription)
        }
    }

    private func delete(_ workout: PlannedWorkout, from event: TrainingSchedule) {
        do {
            try store.delete(workout, from: event.name)
            Task { await planner.remove([workout], time: event.defaultTime, events: store.events) }
        } catch {
            message = Message(title: String(localized: "Lukt niet"), text: error.localizedDescription)
        }
    }

    private func deleteEvent(_ event: TrainingSchedule) {
        do {
            try store.deleteEvent(named: event.name)
            Task { await planner.remove(event.workouts, time: event.defaultTime, events: store.events) }
            dismiss()
        } catch {
            message = Message(title: String(localized: "Lukt niet"), text: error.localizedDescription)
        }
    }

    // MARK: - Weeks

    private struct Week {
        var start: Date
        var workouts: [PlannedWorkout]
    }

    private func weeks(_ workouts: [PlannedWorkout]) -> [Week] {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = .current
        let grouped = Dictionary(grouping: workouts.sorted { $0.date < $1.date }) { w -> Date in
            let day = ScheduleDates.day(w.date) ?? .distantPast
            return cal.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        }
        return grouped.keys.sorted().map { Week(start: $0, workouts: grouped[$0] ?? []) }
    }
}

// MARK: - Hero

/// The top of a goal, in its own colour: its name big, the big day, and how far along you are.
struct GoalHero: View {
    let event: TrainingSchedule
    let progress: GoalProgress

    var body: some View {
        let style = GoalStyle(event)
        VStack(spacing: 0) {
            // The same as the goal's card on the home screen: icon and name, the distance big below.
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: style.icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(style.color)
                        .frame(width: 40, height: 40)
                        .background(style.color.opacity(0.18), in: Circle())
                        .accessibilityHidden(true)
                    Text(verbatim: event.name)
                        .font(.system(size: event.eventKm == nil ? 30 : 24, weight: .bold))
                        // Without a distance, the name is the big thing, so it takes the colour.
                        .foregroundStyle(event.eventKm == nil ? style.color : .white)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                if let km = event.eventKm {
                    (Text(verbatim: Format.km(km)).font(.system(size: 88, weight: .bold))
                        + Text(verbatim: " km").font(.system(size: 38, weight: .bold)))
                        .foregroundStyle(style.color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                if let raceDay = event.raceDate.flatMap(ScheduleDates.day) {
                    Label("\(Format.shortDay(raceDay)) · \(Format.countdown(to: raceDay))", systemImage: "flag.checkered")
                        .font(.subheadline.bold())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("De grote dag: \(Format.day(event.raceDate ?? "")), \(Format.countdown(to: raceDay))", comment: "Hero, for VoiceOver: the race date and the countdown"))
                }
            }
            // No side padding: it lines up with the bar and the workouts below.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 36)
            .padding(.bottom, 36)

            if progress.total > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    progress.counts
                    GoalBar(share: progress.share, color: style.color)
                }
                // No side padding: the counts and bar line up with the workouts below.
                .padding(.vertical, 20)
                // Wider than the header, so the band runs from edge to edge of the screen.
                .background { Color.black.opacity(0.3).padding(.horizontal, -Self.bleed) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Je voortgang"))
                .accessibilityValue(progress.fromHealth
                    ? Text("\(progress.count) van \(progress.total) trainingen gedaan", comment: "Hero progress, for VoiceOver")
                    : Text("\(progress.count) van \(progress.total) trainingen geweest", comment: "Hero progress, for VoiceOver"))
            }
        }
        .foregroundStyle(.white)
        // The colour runs from edge to edge and up under the status bar, also when you pull the list down.
        .background(alignment: .bottom) {
            Theme.card.padding(.horizontal, -Self.bleed).padding(.top, -1200)
        }
    }

    /// How far the colour reaches past the header on each side, to the screen edges.
    private static let bleed: CGFloat = 60
}
