import MapKit
import SwiftUI
import WorkoutKit

struct WorkoutDetailView: View {
    let workout: PlannedWorkout
    let event: TrainingSchedule
    /// Opens the route's map at once, from a reminder or back after leaving the app.
    var openMap = false
    /// And follows you on it, as you left it.
    var followMap = false

    @Environment(Planner.self) private var planner
    @Environment(ScheduleStore.self) private var store
    @Environment(HealthLog.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var showPreview = false
    @State private var showEdit = false
    @State private var routePicker = RoutePickerState()
    /// The route, read here because the map goes at the top and the details further down.
    @State private var route: GPXRoute?
    @State private var routeTitle: String?
    /// Where you really ran, from Apple Health, once you did this workout. Shown only.
    @State private var ran: [CLLocationCoordinate2D] = []
    /// The same run with its heights, for the full map.
    @State private var ranTrack: GPXRoute?
    /// The map grown to the whole screen, the page slid away under it.
    @State private var expanded = false
    @State private var openedMap = false
    /// Following again happens once, when coming back; opened by hand later, it starts on the route.
    @State private var followUsed = false
    /// How far you scrolled the page up over the map, which blurs and darkens it.
    @State private var scrolled: CGFloat = 0
    @State private var mapTop: CGFloat?

    /// A map when there is a planned route, or when you ran this one and Health has where.
    private var hasMap: Bool { route != nil || ran.count >= 2 }
    /// Looked for the route, and for where you ran: until then it is not yet known whether a map comes.
    @State private var routeChecked = false
    @State private var ranChecked = false
    private var showsIcon: Bool {
        !hasMap && routeChecked && (health.done[workout.id] == nil || ranChecked)
    }

    /// How much of the map shows above the page, and how tall the map behind it is.
    private static let mapPeek: CGFloat = 230
    private static let mapHeight: CGFloat = 560
    /// Without a map: the open space above the name where the kind of run shows.
    private static let iconPeek: CGFloat = 200

    /// The workout as stored now, so a route added here shows right away.
    private var current: PlannedWorkout {
        store.event(named: event.name)?.workouts.first { $0.id == workout.id } ?? workout
    }

    /// A workout that is one plain run can take its distance from the route.
    private var isOnePlainRun: Bool {
        let w = current
        return w.warmup == nil && w.cooldown == nil && w.blocks?.count == 1
            && w.blocks?.first?.iterations == 1 && w.blocks?.first?.steps.count == 1
    }

    var body: some View {
        let kind = WorkoutKind(workout, scheduleName: event.name, raceDate: event.raceDate)
        List {
            if hasMap || showsIcon {
                // Like Apple Fitness: the map, or without one the kind of run, lies behind the page,
                // and the page slides up over it. This open space shows it; a tap opens the map.
                Section {
                } header: {
                    Button { if hasMap { expand() } } label: {
                        Color.clear
                            .frame(height: hasMap ? Self.mapPeek : Self.iconPeek)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasMap)
                    .accessibilityHidden(!hasMap)
                    .accessibilityLabel(Text("Kaart met je route"))
                    .accessibilityHint(Text("Opent de kaart op het hele scherm"))
                    // In the list's own space, so the page sliding away under the big map does not count.
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).minY } action: { y in
                        // iOS 18 and later ask the list itself, see ScrollAmount.
                        if #unavailable(iOS 18) {
                            if mapTop == nil { mapTop = y }
                            scrolled = max(0, (mapTop ?? y) - y)
                        }
                    }
                    .textCase(nil)
                    .listRowInsets(EdgeInsets())
                }
            }
            title(kind)

            // What to do first: how the run is built, then the coach's words, short unless you want more.
            Section("Wat ga je doen") {
                ForEach(current.stepLines) { StepLineView(line: $0) }
                if let note = workout.note, !note.isEmpty {
                    MoreText(text: note)
                        .padding(.vertical, 4)
                }
            }

            if let run = health.done[workout.id] {
                results(run)
            }

            RouteSection(workout: current, eventName: event.name,
                         useDistance: isOnePlainRun ? { useDistance($0) } : nil,
                         route: route, routeTitle: routeTitle, ran: ran, picker: $routePicker)

            Section {
                Button {
                    showPreview = true
                } label: {
                    Label("Voeg toe aan je workouts", systemImage: "applewatch")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .listRowBackground(Theme.accent)
            } footer: {
                Text("Komt direct bij je eigen workouts op je Watch, zonder datum.")
            }
        }
        .modifier(ScrollAmount(scrolled: $scrolled))
        // The page slides down and away while the map grows over the whole screen.
        .opacity(expanded ? 0 : 1)
        .offset(y: expanded ? 600 : 0)
        .allowsHitTesting(!expanded)
        .navigationBarTitleDisplayMode(.inline)
        // The bar stays, so the screen's edges do not move while the map grows; only its buttons go.
        .navigationBarBackButtonHidden(expanded)
        .scrollContentBackground(hasMap || showsIcon ? .hidden : .automatic)
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .background(alignment: .top) {
            if hasMap {
                mapBehind
            } else if showsIcon {
                iconBehind(kind)
            }
        }
        .toolbar {
            if !expanded {
                if hasMap {
                    Button("Kaart", systemImage: "map") { expand() }
                }
                Button("Wijzig") { showEdit = true }
            }
        }
        // From a reminder, or back after leaving the app: straight to the map once it is there.
        .onChange(of: hasMap, initial: true) {
            if openMap, hasMap, !openedMap {
                openedMap = true
                expanded = true
                UIApplication.shared.isIdleTimerDisabled = true
            }
        }
        // Again when the list of routes closes: you may have renamed this one.
        .task(id: "\(current.route ?? "")|\(routePicker.list)") {
            let stored = current.route.flatMap { RouteFiles.stored($0) }
            route = stored?.route
            routeTitle = stored?.title
            routeChecked = true
        }
        .task(id: RouteSection.RanKey(run: health.done[workout.id], canAsk: health.canAskRoutes)) {
            guard let run = health.done[workout.id] else { ran = []; ranTrack = nil; ranChecked = true; return }
            ranTrack = await health.ranTrack(run)
            ran = ranTrack?.points.map(\.coordinate) ?? []
            ranChecked = true
        }
        // The route pickers, each on its own layer: SwiftUI shows only one sheet per view.
        .background {
            Color.clear
                .sheet(isPresented: $routePicker.list, onDismiss: {
                    if routePicker.filesAfterList {
                        routePicker.filesAfterList = false
                        routePicker.files = true
                    }
                }) {
                    RoutePicker(current: current.route,
                                onPick: { setRoute($0) },
                                onImport: { routePicker.filesAfterList = true })
                }
        }
        .background {
            Color.clear
                .fileImporter(isPresented: $routePicker.files, allowedContentTypes: [RouteSection.gpx, .xml]) { result in
                    do {
                        setRoute(try RouteFiles.add(from: result.get()))
                    } catch {
                        planner.message = Message(title: String(localized: "Route lukt niet"), text: error.localizedDescription)
                    }
                }
        }
        .sheet(isPresented: $showEdit) {
            AddWorkoutView(
                existingIDs: Set(event.workouts.map(\.id)).subtracting([workout.id]),
                busyDays: Dictionary(grouping: event.workouts.filter { $0.id != workout.id }, by: \.date)
                    .mapValues { $0.map(\.name) },
                editing: workout,
                planNowDefault: planner.onWatch(workout.id, in: event),
                canPlan: !event.isTrial
            ) { new, planNow in
                save(new, planNow: planNow)
            }
        }
        .workoutPreview(WorkoutBuilder.plan(for: workout), isPresented: $showPreview)
        .onChange(of: showPreview) { wasShown, shown in
            // Apple's preview does not tell whether "add" was tapped. You open it to add,
            // so count it as added; "Weg" undoes it.
            if wasShown && !shown { planner.setCustom(workout.id, true) }
        }
    }

    /// The map behind the top of the page: sharp at first, blurred and darker as the page covers it.
    /// Tapped: it grows into the full map.
    private var mapBehind: some View {
        let k = expanded ? 0 : min(1, scrolled / 260)
        // Always as big as the screen, also while it is behind the page: growing it then only
        // slides the page and the fade away, and MapKit never has to resize while it animates.
        return GeometryReader { g in
            RouteMap(route: route, ran: ran, interactive: expanded, workoutID: workout.id,
                     // Behind the page the route sits in the open space above the name.
                     startFollowing: followMap && !followUsed, topInset: 100,
                     bottomInset: Self.mapPeek + 140,
                     elevation: route?.hasElevation == true ? route : ranTrack,
                     onClose: { shrink() })
                .frame(height: g.size.height)
                .blur(radius: 18 * k)
                .overlay {
                    Color.black.opacity(0.5 * k).ignoresSafeArea().allowsHitTesting(false)
                }
                .overlay(alignment: .top) {
                    // Fades into the page, so the name below the map stays easy to read.
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black.opacity(0.7), .black],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: 260)
                        Color.black
                    }
                    .padding(.top, Self.mapHeight - 260)
                    .ignoresSafeArea()
                    .opacity(expanded ? 0 : 1)
                    .allowsHitTesting(false)
                }
        }
        .allowsHitTesting(expanded)
        .accessibilityHidden(!expanded)
        .accessibilityAction(.escape) { shrink() }
    }

    /// Without a map: the kind of run, big and sharp on a soft glow behind the page. It only
    /// blurs once you scroll the page over it, like the map does.
    private func iconBehind(_ kind: WorkoutKind) -> some View {
        let k = min(1, scrolled / 200)
        return GeometryReader { g in
            ZStack {
                // Fades out well inside its space, so the glow has no edges.
                RadialGradient(colors: [kind.color.opacity(0.28), .clear],
                               center: .center, startRadius: 20, endRadius: 170)
                Image(systemName: kind.icon)
                    .font(.system(size: 130, weight: .semibold))
                    .foregroundStyle(kind.color.opacity(0.7))
            }
            // In the open space between the bar at the top and the name.
            .frame(width: g.size.width, height: Self.iconPeek + 240)
            .offset(y: -120)
            .blur(radius: 18 * k)
            .opacity(1 - 0.6 * k)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func expand() {
        // Running with the map open: keep the screen on.
        UIApplication.shared.isIdleTimerDisabled = true
        withAnimation(.smooth(duration: 0.5)) { expanded = true }
    }

    private func shrink() {
        UIApplication.shared.isIdleTimerDisabled = false
        followUsed = true
        withAnimation(.smooth(duration: 0.5)) { expanded = false }
    }

    /// Its kind, name and day, and where it stands.
    private func title(_ kind: WorkoutKind) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(workout.name)
                    .font(.system(size: 32, weight: .bold))
                Text(Format.day(workout.date))
                    .font(.headline)
                    .foregroundStyle(kind.color)
                if planner.customIDs.contains(workout.id) {
                    HStack {
                        Label("Bij je eigen workouts op je Watch", systemImage: "applewatch")
                            .font(.subheadline)
                            .foregroundStyle(Theme.accent)
                        Spacer()
                        Button("Weg") { planner.setCustom(workout.id, false) }
                            .font(.caption.bold())
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                    }
                }
                if health.done[workout.id] != nil {
                    Label("Gedaan", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(Theme.accent)
                }
                if planner.onWatch(workout.id, in: event) {
                    Label(ScheduleDates.watchVisibleFrom(workout.date).map {
                              String(localized: "Toegevoegd, verschijnt \(Format.shortDay($0).lowercased()) op je Watch", comment: "The day, like do 26 nov")
                          } ?? String(localized: "Staat op je Watch"),
                          systemImage: "applewatch")
                        .font(.subheadline)
                        .foregroundStyle(Theme.accent)
                    if ScheduleDates.watchVisibleFrom(workout.date) != nil {
                        Text("Zie je hem nog niet in Rondje op je Watch? Dat klopt, hij staat daar op de dag zelf. Eerder kijken: open Workout, tik bij Rondje op de drie puntjes en dan op View More. Onder Upcoming staat hij.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else if ScheduleDates.isPast(workout.date), health.done[workout.id] == nil {
                    Label("Geweest", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
            .listRowBackground(Color.clear)
    }
    }

    /// How the run went, from Apple Health.
    private func results(_ run: DoneRun) -> some View {
        Section("Resultaat") {
            LabeledContent("Wanneer", value: run.start.formatted(
                .dateTime.weekday(.wide).day().month(.wide).hour().minute().locale(Format.locale)))
            if let km = run.km, km > 0.05 {
                LabeledContent("Afstand", value: DoneRun.kmText(km))
            }
            LabeledContent("Tijd", value: DoneRun.timeText(run.minutes))
            if let pace = run.pace {
                LabeledContent("Tempo", value: pace)
            }
            if let hr = run.heartRate {
                LabeledContent("Gemiddelde hartslag", value: String(localized: "\(Int(hr.rounded())) per minuut", comment: "Average heart rate, beats per minute"))
            }
        }
    }

    private func setRoute(_ file: String) {
        do {
            try store.setRoute(file, for: workout.id, in: event.name)
        } catch {
            planner.message = Message(title: String(localized: "Route lukt niet"), text: error.localizedDescription)
        }
    }

    /// Makes the route's distance the workout's distance, and updates the Watch when it is on there.
    private func useDistance(_ km: Double) {
        let old = current
        var new = old
        guard var block = new.blocks?.first, var step = block.steps.first else { return }
        step.goal = GoalSpec(type: .distance, value: km, unit: "km")
        block.steps[0] = step
        new.blocks = [block]
        let onWatch = planner.onWatch(old.id, in: event)
        do {
            try store.replace(old, with: new, in: event.name)
        } catch {
            planner.message = Message(title: String(localized: "Lukt niet"), text: error.localizedDescription)
            return
        }
        if onWatch {
            Task {
                await planner.remove([old], in: event, events: store.events)
                await planner.put([new], in: event, title: String(localized: "Gewijzigd"), events: store.events)
            }
        }
    }

    private func save(_ new: PlannedWorkout, planNow: Bool) {
        var new = new
        let old = current
        if new.route == nil { new.route = old.route }
        let wasOnWatch = planner.onWatch(old.id, in: event)
        let wasCustom = planner.customIDs.contains(old.id)
        do {
            try store.replace(old, with: new, in: event.name)
        } catch {
            planner.message = Message(title: String(localized: "Lukt niet"), text: error.localizedDescription)
            return
        }
        Task {
            if wasOnWatch { await planner.remove([old], in: event, events: store.events) }
            if planNow { await planner.put([new], in: event, title: String(localized: "Gewijzigd"), events: store.events) }
            if wasCustom {
                planner.setCustom(old.id, false)
                planner.message = Message(title: String(localized: "Gewijzigd"),
                    text: String(localized: "De oude versie staat nog bij je eigen workouts op je Watch. Haal die daar weg en voeg de nieuwe toe met Voeg toe aan je workouts.", comment: "Voeg toe aan je workouts is the button title on this screen; use its translation"))
            }
        }
        dismiss() // back to the list, which shows the new version
    }
}

/// A longer text cut to a few lines, with Meer to read all of it.
struct MoreText: View {
    let text: String
    var lines = 4
    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var shortHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .lineSpacing(3)
                .lineLimit(expanded ? nil : lines)
                .textSelection(.enabled)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !expanded { shortHeight = $0 } }
                // The whole text, unseen, to know whether it is cut.
                .background(alignment: .top) {
                    Text(text)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                }
            if expanded || fullHeight > shortHeight + 1 {
                Button(expanded ? "Minder" as LocalizedStringKey : "Meer") {
                    withAnimation { expanded.toggle() }
                }
                .font(.subheadline.bold())
                .foregroundStyle(Theme.accent)
                .buttonStyle(.borderless)
            }
        }
    }
}

/// How far the page is scrolled from its top, straight from the list.
struct ScrollAmount: ViewModifier {
    @Binding var scrolled: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                scrolled = max(0, y)
            }
        } else {
            content
        }
    }
}
