import SwiftUI
import UIKit

// Your goal: the next workout, and all workouts grouped by week. It is the app's home screen.

struct EventView: View {
    @State private var eventName: String
    /// Starts a new goal, which replaces this one once it is made. True: only trying one out.
    var onNewGoal: ((Bool) -> Void)?

    init(eventName: String, onNewGoal: ((Bool) -> Void)? = nil) {
        _eventName = State(initialValue: eventName)
        self.onNewGoal = onNewGoal
    }

    @Environment(ScheduleStore.self) private var store
    @Environment(Planner.self) private var planner
    @Environment(HealthLog.self) private var health

    @State private var showAdd = false
    @State private var showEdit = false
    @State private var showEditSchedule = false
    @State private var confirmDelete = false
    @State private var confirmNew = false
    @State private var confirmEndTrial = false
    @State private var showReminders = false
    @State private var showRemindersIntro = false
    @Environment(Reminders.self) private var reminders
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
        // The name stands big in the hero, so the middle of the bar stays empty. The title still
        // names the back button on a workout.
        .navigationTitle(eventName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text(verbatim: "") }
            // A title, not a button: on iOS 26 without the glass that buttons get.
            if #available(iOS 26, *) {
                ToolbarItem(placement: .topBarLeading) { yourPlan(trial: isTrial) }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .topBarLeading) { yourPlan(trial: isTrial) }
            }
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
            if let workout = nextWorkout(event) {
                Section("Volgende training") {
                    NavigationLink {
                        WorkoutDetailView(workout: workout, event: event)
                    } label: {
                        nextCard(workout, event: event)
                    }
                }
            }
            if health.canAsk {
                healthCard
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
                                onWatch: planner.onWatch(w.id, in: event),
                                custom: planner.customIDs.contains(w.id),
                                done: health.done[w.id]
                            )
                        }
                        .swipeActions {
                            Button("Verwijder", systemImage: "trash", role: .destructive) {
                                delete(w, from: event)
                            }
                            if event.isTrial {
                                // A goal you try out stays off the Watch.
                            } else if planner.onWatch(w.id, in: event) {
                                Button("Van Watch", systemImage: "applewatch.slash") {
                                    Task { await planner.remove([w], in: event, events: store.events) }
                                }
                                .tint(.gray)
                            } else if !ScheduleDates.isPast(w.date) {
                                Button("Op Watch", systemImage: "applewatch") {
                                    Task { await planner.put([w], in: event, title: String(localized: "Toegevoegd", comment: "Alert title: added to the Watch"), events: store.events) }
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
                    if event.isTrial {
                        Button("Terug naar je plan", systemImage: "arrow.uturn.backward") { confirmEndTrial = true }
                    }
                    if onNewGoal != nil {
                        Button("Nieuw doel", systemImage: "flag") { confirmNew = true }
                    }
                    if !event.isTrial {
                        Button("Zet alles op Watch", systemImage: "applewatch") {
                            Task { await planner.put(event.workouts, in: event, title: String(localized: "\(event.name) toegevoegd", comment: "Alert title, the goal name"), events: store.events) }
                        }
                        .disabled(event.workouts.allSatisfy { ScheduleDates.isPast($0.date) || planner.onWatch($0.id, in: event) })
                    }
                    Button("Herinneringen", systemImage: "bell") { showReminders = true }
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

        .sheet(isPresented: $showReminders) { RemindersView() }
        .sheet(isPresented: $showRemindersIntro) { RemindersIntro() }
        // Once, when there is a plan to be reminded of: why, and then Apple's own question.
        .task(id: mayAskReminders(event)) {
            guard mayAskReminders(event) else { return }
            try? await Task.sleep(for: .seconds(1))
            await reminders.refreshStatus()
            guard mayAskReminders(event), reminders.status == .notDetermined,
                  !showAdd, !showEdit, !showEditSchedule, !showReminders else { return }
            showRemindersIntro = true
        }
        .sheet(isPresented: $showEditSchedule) {
            EditScheduleView(event: event)
        }
        .sheet(isPresented: $showEdit) {
            EditEventView(original: event) { newName in eventName = newName }
        }
        // While trying out a goal: always in sight, with the way back to your own plan.
        .safeAreaInset(edge: .bottom) {
            if event.isTrial { trialBar }
        }
        .sheet(isPresented: $showAdd) {
            AddWorkoutView(
                existingIDs: Set(event.workouts.map(\.id)),
                busyDays: Dictionary(grouping: event.workouts, by: \.date).mapValues { $0.map(\.name) },
                canPlan: !event.isTrial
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
        .alert("Nieuw doel beginnen?", isPresented: $confirmNew) {
            Button("Begin") { onNewGoal?(false) }
            Button { onNewGoal?(true) } label: { event.isTrial ? Text("Nieuwe proef") : Text("Alleen uitproberen") }
            Button("Annuleer", role: .cancel) {}
        } message: {
            if event.isTrial {
                Text("Een nieuwe proef vervangt dit proefdoel. Begin je een echt doel, dan gaat ook je eigen plan weg, met al zijn trainingen, ook van je Watch.")
            } else {
                Text("Rondje traint voor één doel tegelijk. Maak je het nieuwe doel, dan gaat \(event.name) weg, met al zijn trainingen, ook van je Watch. Wil je alleen iets uitproberen? Dan blijft je plan gewoon staan.", comment: "The current goal's name")
            }
        }
        .alert("Proefdoel weggooien?", isPresented: $confirmEndTrial) {
            Button("Gooi weg", role: .destructive) { endTrial() }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text("\(event.name) gaat weg en je ziet weer je eigen plan, precies zoals het was.", comment: "The trial goal's name")
        }
    }

    private var isTrial: Bool { store.event(named: eventName)?.isTrial == true }

    private var trialBar: some View {
        HStack(spacing: 12) {
            Label("Proefdoel", systemImage: "flask")
                .font(.subheadline.bold())
            Spacer(minLength: 0)
            Button {
                confirmEndTrial = true
            } label: {
                Text("Terug naar je plan")
                    .font(.subheadline.bold())
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private func endTrial() {
        do {
            try store.endTrial()
        } catch {
            message = Message(title: String(localized: "Lukt niet"), text: error.localizedDescription)
        }
    }

    private func yourPlan(trial: Bool) -> some View {
        (trial ? Text("Proefdoel") : Text("Je plan"))
            .font(.title3.bold())
            .foregroundStyle(.white)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Next workout

    /// The first workout that is not behind you and that you did not run yet.
    private func nextWorkout(_ event: TrainingSchedule) -> PlannedWorkout? {
        event.workouts
            .filter { !ScheduleDates.isPast($0.date) && health.done[$0.id] == nil }
            .min { $0.date < $1.date }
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
                    .font(.system(size: 22, weight: .bold))
                Text(WorkoutText.text(for: w, zones: false, separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 6)
    }

    private func relativeDay(_ day: String) -> String {
        guard let date = ScheduleDates.day(day) else { return day }
        let cal = ScheduleDates.calendar
        if cal.isDateInToday(date) { return String(localized: "Vandaag") }
        if cal.isDateInTomorrow(date) { return String(localized: "Morgen") }
        return Format.shortDay(date)
    }

    /// Asks once to link Apple Health, so workouts tick themselves off.
    /// Apple Health first: one question at a time.
    private func mayAskReminders(_ event: TrainingSchedule) -> Bool {
        reminders.canAsk && !health.canAsk && !event.isTrial && !event.workouts.isEmpty
    }

    private var healthCard: some View {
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

    // MARK: - Week header

    private func weekHeader(_ week: Week, event: TrainingSchedule) -> some View {
        Text("Week van \(Format.dayMonth(week.start))")
    }

    // MARK: - Actions

    private func add(_ workout: PlannedWorkout, to event: TrainingSchedule, planNow: Bool) {
        do {
            try store.add(workout, to: event.name)
            if planNow {
                Task { await planner.put([workout], in: event, title: String(localized: "Op je Watch gezet"), events: store.events) }
            }
        } catch {
            message = Message(title: String(localized: "Lukt niet"), text: error.localizedDescription)
        }
    }

    private func delete(_ workout: PlannedWorkout, from event: TrainingSchedule) {
        do {
            try store.delete(workout, from: event.name)
            Task { await planner.remove([workout], in: event, events: store.events) }
        } catch {
            message = Message(title: String(localized: "Lukt niet"), text: error.localizedDescription)
        }
    }

    private func deleteEvent(_ event: TrainingSchedule) {
        do {
            try store.deleteEvent(named: event.name)
            // The home screen then shows the welcome screen, to start a new goal.
            Task { await planner.remove(event.workouts, in: event, events: store.events) }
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
    /// How far the header sits from the screen edges, so the colour can run exactly to them
    /// and its rounded bottom corners land on screen.
    @State private var margin: CGFloat = 20

    private var bottom: UnevenRoundedRectangle {
        UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32, style: .continuous)
    }

    var body: some View {
        let style = GoalStyle(event)
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                Image(systemName: style.icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(style.color)
                    .frame(width: 52, height: 52)
                    .background(style.color.opacity(0.18), in: Circle())
                    .accessibilityHidden(true)
                Text(verbatim: event.name)
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(style.color)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                if let raceDay = event.raceDate.flatMap(ScheduleDates.day) {
                    Label("\(Format.shortDay(raceDay)) · \(Format.countdown(to: raceDay))", systemImage: "flag.checkered")
                        .font(.subheadline.bold())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("De grote dag: \(Format.day(event.raceDate ?? "")), \(Format.countdown(to: raceDay))", comment: "Hero, for VoiceOver: the race date and the countdown"))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 36)
            .padding(.bottom, 40)

            if progress.total > 0 {
                VStack(alignment: .leading, spacing: 14) {
                    progress.counts
                    GoalBar(share: progress.share, color: style.color)
                }
                // No side padding: the counts and bar line up with the workouts below.
                .padding(.vertical, 20)
                // Wider than the header, so the band runs from edge to edge of the screen.
                .background { bottom.fill(.black.opacity(0.3)).padding(.horizontal, -margin) }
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
            bottom.fill(Theme.card).padding(.horizontal, -margin).padding(.top, -1200)
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { margin = max(0, $0) }
    }
}
