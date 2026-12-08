import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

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
    /// True while the hero is under the buttons: they are white then.
    @State private var heroOnTop = true
    /// Where the hero starts on screen, and how far the list is scrolled: together where the
    /// hero would start when not scrolled, so its photo can run up to the top of the screen.
    @State private var heroTop: CGFloat = 0
    @State private var scrolled: CGFloat = 0
    #if DEBUG
    /// Picking a photo for the Fotolab, in test builds only.
    @State private var photoLab = false
    #endif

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
                GoalHero(event: event, above: max(0, heroTop + scrolled))
                    .textCase(nil)
                    .listRowInsets(EdgeInsets())
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY > 110 } action: { heroOnTop = $0 }
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { heroTop = $0 }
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
        .modifier(ScrollAmount(scrolled: $scrolled))
        #if DEBUG
        .modifier(PhotoLabPicker(picking: $photoLab))
        #endif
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
                    #if DEBUG
                    PhotoLabMenu(picking: $photoLab)
                    #endif
                    Button("Verwijder doel", systemImage: "trash", role: .destructive) {
                        confirmDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                Button("Training toevoegen", systemImage: "plus") { showAdd = true }
            }
        }
        // White over the photo, which is in the goal's colour; lime once it scrolled away.
        .tint(heroOnTop ? .white : Theme.accent)

        .sheet(isPresented: $showReminders) { RemindersView() }
        .sheet(isPresented: $showRemindersIntro) { RemindersIntro() }
        // Once, when there is a plan to be reminded of: why, and then Apple's own question.
        .task(id: mayAskReminders(event)) {
            guard mayAskReminders(event) else { return }
            try? await Task.sleep(for: .seconds(1))
            await reminders.refreshStatus()
            guard mayAskReminders(event),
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

/// The top of a goal: a photo of running that fits the goal, with its name and the big day over it.
struct GoalHero: View {
    let event: TrainingSchedule
    /// How far the screen's top is above the hero when the list is not scrolled, plus how far you
    /// pull it down: the photo runs up under the status bar and grows when you pull.
    var above: CGFloat = 0
    /// How far the header sits from the screen edges, so the photo can run exactly to them.
    @State private var margin: CGFloat = 20

    var body: some View {
        let style = GoalStyle(event)
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: event.name.uppercased())
                .font(.system(size: 44, weight: .black))
                .fontWidth(.condensed)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .shadow(color: .black.opacity(0.4), radius: 12, y: 2)
                .accessibilityLabel(Text(verbatim: event.name))
                .accessibilityAddTraits(.isHeader)
            if let raceDay = event.raceDate.flatMap(ScheduleDates.day) {
                Label("\(Format.shortDay(raceDay)) · \(Format.countdown(to: raceDay))", systemImage: "flag.checkered")
                    .font(.subheadline.bold())
                    .foregroundStyle(style.color)
                    .accessibilityLabel(Text("De grote dag: \(Format.day(event.raceDate ?? "")), \(Format.countdown(to: raceDay))", comment: "Hero, for VoiceOver: the race date and the countdown"))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 400, alignment: .bottomLeading)
        .padding(.top, 20)
        .padding(.bottom, 12)
        .background(alignment: .bottom) {
            GoalPhoto(style: style)
                .padding(.top, -above)
                .padding(.horizontal, -margin)
                .accessibilityHidden(true)
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { margin = max(0, $0) }
    }
}

/// The goal's photo, filling its space with the runner in sight, in two tones of the goal's colour.
/// Dark at the top for the status bar; at the bottom, where the name stands, it blurs and fades
/// into the black of the page.
private struct GoalPhoto: View {
    let style: GoalStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// While it glitches: which glitch, so each frame of a burst looks different.
    @State private var glitch: UInt64?

    var body: some View {
        GeometryReader { g in
            let image = GoalPhotoTones.image(for: style)
            let ratio = image.map { $0.size.width / max(1, $0.size.height) } ?? 1.5
            let width = max(g.size.width, g.size.height * ratio)
            let height = width / ratio
            // The runner in the middle, without showing past the photo's edges.
            let x = min(0, max(g.size.width - width, g.size.width / 2 - width * focus))
            let slices = glitch.map { Self.slices($0, height: height) } ?? []
            ZStack {
                ZStack {
                    photo(image)
                    if glitch != nil {
                        // Electric edges while it glitches: the photo again in cyan and magenta, a
                        // little to the side. Lighten only shows them where they are brighter.
                        photo(image).colorMultiply(Color(red: 0, green: 1, blue: 1))
                            .offset(x: 7).blendMode(.lighten)
                        photo(image).colorMultiply(Color(red: 1, green: 0, blue: 1))
                            .offset(x: -7).blendMode(.lighten)
                    }
                    // Bands of the photo jumping sideways, some lit up.
                    ForEach(slices.indices, id: \.self) { i in
                        let slice = slices[i]
                        photo(image)
                            .colorMultiply(slice.tint)
                            .brightness(slice.light)
                            .offset(x: slice.shift)
                            .mask {
                                Rectangle().frame(width: width, height: slice.height).position(x: width / 2, y: slice.top)
                            }
                    }
                }
                .compositingGroup()
                .offset(x: slices.first.map { $0.shift / 8 } ?? 0)
                // Fine lines across, like an old screen.
                Canvas { context, size in
                    var y: CGFloat = 0
                    while y < size.height {
                        context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(0.16)))
                        y += 3
                    }
                }
                // The same photo, soft, showing more the lower it gets.
                photo(image)
                    .blur(radius: 18, opaque: true)
                    .mask {
                        LinearGradient(stops: [.init(color: .clear, location: 0.55),
                                               .init(color: .black, location: 0.85)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: g.size.height)
                    }
            }
            .frame(width: width, height: height)
            .offset(x: x, y: (g.size.height - height) / 2)
        }
        .clipped()
        .overlay {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 160)
                Spacer(minLength: 0)
                LinearGradient(stops: [.init(color: .clear, location: 0),
                                       .init(color: .black.opacity(0.6), location: 0.5),
                                       .init(color: .black, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 210)
            }
        }
        // Every few seconds a short burst of glitches; never with Reduce Motion.
        .task(id: reduceMotion) {
            glitch = nil
            guard !reduceMotion else { return }
            var wait = 0.8
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(wait))
                for _ in 0..<Int.random(in: 3...6) where !Task.isCancelled {
                    glitch = .random(in: 1...UInt64.max)
                    try? await Task.sleep(for: .milliseconds(Int.random(in: 40...90)))
                }
                glitch = nil
                wait = .random(in: 2.5...5)
            }
        }
    }

    /// Where the runner stands in the photo.
    private var focus: CGFloat {
        #if DEBUG
        if PhotoLab.shared.photo != nil { return PhotoLab.shared.focus }
        #endif
        return style.photoFocus
    }

    @ViewBuilder
    private func photo(_ image: UIImage?) -> some View {
        if let image {
            Image(uiImage: image).resizable()
        } else {
            style.color.opacity(0.3)
        }
    }

    private struct Slice {
        let top: CGFloat
        let height: CGFloat
        let shift: CGFloat
        let tint: Color
        let light: Double
    }

    /// The bands of one glitch: the same glitch always gives the same bands.
    private static func slices(_ glitch: UInt64, height: CGFloat) -> [Slice] {
        var random = Shuffle(glitch)
        // Some bands electric blue, some flashing bright, the rest only moved.
        let looks: [(Color, Double)] = [(Color(red: 0.5, green: 1, blue: 1), 0.15), (.white, 0), (.white, 0.3), (.white, 0)]
        return (0..<9).map { i in
            let look = looks[i % looks.count]
            return Slice(top: random.next() * height, height: 3 + random.next() * 38,
                         shift: (random.next() - 0.5) * 90, tint: look.0, light: look.1)
        }
    }
}

/// The same numbers from the same start, so a glitch does not change while it is drawn again.
private struct Shuffle {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }

    mutating func next() -> CGFloat {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return CGFloat((z ^ (z >> 31)) >> 11) / CGFloat(UInt64(1) << 53)
    }
}

/// Makes the goal photos once, in two tones of the goal's colour.
@MainActor
enum GoalPhotoTones {
    private static var made: [String: UIImage] = [:]
    private static let context = CIContext()

    static func image(for style: GoalStyle) -> UIImage? {
        #if DEBUG
        if let own = PhotoLab.shared.photo {
            return toned(own, style, key: "lab \(ObjectIdentifier(own).hashValue) \(style.photo)")
        }
        #endif
        guard let photo = UIImage(named: style.photo) else { return nil }
        return toned(photo, style, key: style.photo)
    }

    private static func toned(_ photo: UIImage, _ style: GoalStyle, key: String) -> UIImage {
        if let done = made[key] { return done }
        guard let source = photo.cgImage else { return photo }
        let input = CIImage(cgImage: source)
        // Every photo equally light, so a dark night photo gets as much colour as a sunny one.
        let gamma = CIFilter.gammaAdjust()
        gamma.inputImage = input
        gamma.power = Float(min(2, max(0.4, log(0.38) / log(max(0.02, lightness(input))))))
        // A bit more contrast, so the runner stands out of the colour.
        let contrast = CIFilter.colorControls()
        contrast.inputImage = gamma.outputImage
        contrast.contrast = 1.15
        let tones = CIFilter.falseColor()
        tones.inputImage = contrast.outputImage
        tones.color0 = CIColor(color: UIColor(style.shade))
        tones.color1 = CIColor(color: UIColor(style.color))
        guard let output = tones.outputImage,
              let made = context.createCGImage(output, from: input.extent) else { return photo }
        let image = UIImage(cgImage: made)
        self.made[key] = image
        return image
    }

    /// How light the photo is on average, from 0 to 1.
    private static func lightness(_ image: CIImage) -> Double {
        let average = CIFilter.areaAverage()
        average.inputImage = image
        average.extent = image.extent
        guard let pixel = average.outputImage else { return 0.38 }
        var rgba = [UInt8](repeating: 0, count: 4)
        context.render(pixel, toBitmap: &rgba, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8, colorSpace: nil)
        return (0.299 * Double(rgba[0]) + 0.587 * Double(rgba[1]) + 0.114 * Double(rgba[2])) / 255
    }
}
