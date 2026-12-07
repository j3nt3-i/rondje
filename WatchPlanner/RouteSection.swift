import Charts
import MapKit
import SwiftUI
import UniformTypeIdentifiers

// The route part of a workout: add a GPX file or one you used before, see it on a map
// with its climbs, and use its distance for the workout.

struct RouteSection: View {
    let workout: PlannedWorkout
    let eventName: String
    /// Sets the workout's distance to this many km. Nil when the workout is more than one plain run.
    let useDistance: ((Double) -> Void)?

    /// Read by the workout screen, which shows the map at the top.
    let route: GPXRoute?
    /// The route's name, yours or the one in the file.
    let routeTitle: String?
    /// Where you really ran, from Apple Health, once you did this workout. Shown only.
    let ran: [CLLocationCoordinate2D]

    @Environment(ScheduleStore.self) private var store
    @Environment(Planner.self) private var planner
    @Environment(HealthLog.self) private var health
    /// Opens the list of your routes or Files. Those are shown by the workout screen, outside the list:
    /// a sheet in a list row stops working once its row is replaced, as happens when a route is picked.
    @Binding var picker: RoutePickerState

    static let gpx = UTType(filenameExtension: "gpx", conformingTo: .xml) ?? .xml

    var body: some View {
        Section {
            // The map is behind the top of the workout; its heights are under the full map.
            if ran.isEmpty, health.done[workout.id] != nil, health.canAskRoutes {
                Button("Laat zien waar je liep", systemImage: "figure.run") {
                    Task { await health.askRoutes() }
                }
            }
            if let route {
                if !ran.isEmpty { legend }
                stats(route)
                if let useDistance, let km = Self.rounded(route.km), km != currentKm {
                    Button {
                        useDistance(km)
                    } label: {
                        Label("Gebruik \(DoneRun.kmText(km)) als afstand", systemImage: "ruler")
                    }
                }
                routeButton("Kies een andere route", icon: "arrow.triangle.2.circlepath")
                Button("Haal route weg", systemImage: "minus.circle", role: .destructive) { setRoute(nil) }
            } else {
                routeButton("Voeg een route toe", icon: "map")
            }
        } header: {
            if route != nil, let routeTitle {
                Text(verbatim: "\(String(localized: "Route")) · \(routeTitle)")
            } else {
                Text("Route")
            }
        } footer: {
            Text("Je ziet de route hier, niet op je Watch. Apple laat apps geen route naar Workout sturen.")
        }
    }

    /// Reads the route you ran again when the run or the permission changes.
    struct RanKey: Equatable {
        var run: DoneRun?
        var canAsk: Bool
    }

    /// Which line is which, under the map.
    private var legend: some View {
        HStack(spacing: 18) {
            legendItem(Theme.accent, "Gepland")
            legendItem(RouteMap.ranColor, "Gelopen")
            Spacer(minLength: 0)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private func legendItem(_ color: Color, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(color).frame(width: 18, height: 5)
                .accessibilityHidden(true)
            Text(text)
        }
    }

    private var currentKm: Double? {
        guard let goal = workout.blocks?.first?.steps.first?.goal, goal.type == .distance else { return nil }
        return goal.value
    }

    /// Kilometres to one decimal, like the Watch shows them.
    static func rounded(_ km: Double) -> Double? {
        let r = (km * 10).rounded() / 10
        return r > 0 ? r : nil
    }

    private func stats(_ route: GPXRoute) -> some View {
        HStack(spacing: 0) {
            stat(DoneRun.kmText(route.km), "Afstand", "point.topleft.down.to.point.bottomright.curvepath")
            if route.hasElevation {
                stat("\(Int(route.climb.rounded())) m", "Omhoog", "arrow.up.right")
                stat("\(Int(route.descent.rounded())) m", "Omlaag", "arrow.down.right")
            }
        }
        .padding(.vertical, 4)
    }

    private func stat(_ value: String, _ label: LocalizedStringKey, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(label, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.system(size: 20, weight: .bold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Opens your routes when you have any, otherwise straight to Files.
    private func routeButton(_ title: LocalizedStringKey, icon: String) -> some View {
        Button(title, systemImage: icon) {
            if RouteFiles.all().isEmpty { picker.files = true } else { picker.list = true }
        }
    }

    private func setRoute(_ name: String?) {
        do {
            try store.setRoute(name, for: workout.id, in: eventName)
        } catch {
            planner.message = Message(title: String(localized: "Route lukt niet"), text: error.localizedDescription)
        }
    }
}

/// Sees your fingers on the map without taking them from it. Touches that start at the bottom
/// edge are the swipe home, not the map.
struct MapTouches: UIViewRepresentable {
    var changed: (Bool) -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.changed = changed
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) { probe.changed = changed }

    static func dismantleUIView(_ probe: Probe, coordinator: ()) { probe.detach() }

    /// Puts a watcher on the window, which sees every touch before the map does.
    final class Probe: UIView {
        var changed: ((Bool) -> Void)?
        private var watcher: Watcher?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard let window else { return }
            let w = Watcher()
            w.probe = self
            w.cancelsTouchesInView = false
            w.delaysTouchesBegan = false
            w.delaysTouchesEnded = false
            w.delegate = w
            window.addGestureRecognizer(w)
            watcher = w
        }

        func detach() {
            if let watcher { watcher.view?.removeGestureRecognizer(watcher) }
            watcher = nil
        }
    }

    /// Never recognises anything, so it never gets in the way; it only counts touches on the map.
    final class Watcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
        weak var probe: Probe?
        private var onMap = Set<UITouch>()
        private var reported = false

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            for t in touches where isOnMap(t) { onMap.insert(t) }
            report()
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches, event) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches, event) }

        override func reset() {
            super.reset()
            onMap.removeAll()
            report()
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        private func lift(_ touches: Set<UITouch>, _ event: UIEvent) {
            onMap.subtract(touches)
            report()
            let all = event.allTouches ?? []
            if all.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) { state = .failed }
        }

        private func report() {
            let down = !onMap.isEmpty
            guard down != reported else { return }
            reported = down
            probe?.changed?(down)
        }

        /// On the map itself, not on a button over it, and not the swipe up from the bottom edge.
        private func isOnMap(_ t: UITouch) -> Bool {
            guard let window = view, t.location(in: window).y < window.bounds.height - 44 else { return false }
            var v = t.view
            while let current = v {
                if current is MKMapView { return true }
                v = current.superview
            }
            return false
        }
    }
}

/// For now: what the full map did, to find why following stops on a real iPhone. Only events,
/// never where you are. Kept to the last 300 lines in Caches.
enum MapLog {
    private static let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("maplog.txt")

    static func note(_ text: String) {
        let line = "\(Date.now.formatted(.iso8601.time(includingFractionalSeconds: true))) \(text)\n"
        var lines = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n", omittingEmptySubsequences: true)
        if lines.count > 300 { lines.removeFirst(lines.count - 300) }
        try? (lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n") + line).write(to: url, atomically: true, encoding: .utf8)
    }
}

/// The full map you had open, kept for a few hours: leave Rondje during a run, or iOS closes it,
/// and it opens on that map again, following you if you were. Only which workout, never where you are.
enum MapMemory {
    struct Saved: Codable {
        var workoutID: String
        var following: Bool
        var tilted: Bool
        var at: Date
    }

    private static let key = "openMap"
    private static let hours: Double = 3

    static func save(_ workoutID: String, following: Bool, tilted: Bool) {
        let saved = Saved(workoutID: workoutID, following: following, tilted: tilted, at: .now)
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: key)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }

    /// The map from the last few hours, if any.
    static var recent: Saved? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              Date.now.timeIntervalSince(saved.at) < hours * 3600 else { return nil }
        return saved
    }
}

// MARK: - Your routes

/// Which route picker is open: the list of your routes, or Files.
struct RoutePickerState {
    var list = false
    var files = false
    /// Set in the list: open Files once the list has closed.
    var filesAfterList = false
}

/// Every GPX you added, to use again for another run, or a new one from Files.
struct RoutePicker: View {
    let current: String?
    let onPick: (String) -> Void
    let onImport: () -> Void

    @Environment(ScheduleStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var routes: [StoredRoute] = []
    @State private var toForget: StoredRoute?
    @State private var toRename: StoredRoute?
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Uit Bestanden", systemImage: "folder") {
                        onImport()
                        dismiss()
                    }
                } footer: {
                    Text("Een GPX-bestand, bijvoorbeeld van Strava, Komoot of Garmin.")
                }
                if !routes.isEmpty {
                    Section("Je routes") {
                        ForEach(routes) { r in
                            Button {
                                onPick(r.file)
                                dismiss()
                            } label: {
                                row(r)
                            }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button("Verwijder", systemImage: "trash", role: .destructive) { toForget = r }
                            }
                            .swipeActions(edge: .leading) {
                                Button("Wijzig naam", systemImage: "pencil") { rename(r) }
                                    .tint(Theme.accent)
                            }
                            .contextMenu {
                                Button("Wijzig naam", systemImage: "pencil") { rename(r) }
                                Button("Verwijder", systemImage: "trash", role: .destructive) { toForget = r }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Kies een route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuleer") { dismiss() }
                }
            }
            .task { routes = RouteFiles.all() }
            .alert("Naam van de route", isPresented: Binding(
                get: { toRename != nil }, set: { if !$0 { toRename = nil } })) {
                TextField(toRename?.route.name ?? String(localized: "Naam"), text: $newName)
                Button("Bewaar") {
                    guard let r = toRename else { return }
                    RouteFiles.rename(r.file, to: newName)
                    routes = RouteFiles.all()
                }
                Button("Annuleer", role: .cancel) {}
            } message: {
                Text("Leeg laten geeft de naam uit het bestand.")
            }
            .confirmationDialog("Route verwijderen?", isPresented: Binding(
                get: { toForget != nil }, set: { if !$0 { toForget = nil } }), titleVisibility: .visible) {
                Button("Verwijder", role: .destructive) {
                    guard let r = toForget else { return }
                    try? store.forgetRoute(r.file)
                    routes.removeAll { $0.file == r.file }
                }
            } message: {
                if let r = toForget, store.uses(ofRoute: r.file) > 0 {
                    Text("Hij verdwijnt ook bij de trainingen waar hij nu bij staat.")
                }
            }
        }
    }

    private func rename(_ r: StoredRoute) {
        newName = r.ownName ?? r.route.name ?? ""
        toRename = r
    }

    private func row(_ r: StoredRoute) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 38, height: 38)
                .background(Theme.accent.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: r.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(verbatim: [
                    DoneRun.kmText(r.route.km),
                    r.route.hasElevation ? String(localized: "\(Int(r.route.climb.rounded())) m omhoog", comment: "Climb of a route, like 205 m omhoog") : nil,
                ].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if r.file == current {
                Image(systemName: "checkmark")
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel(Text("Gekozen"))
            }
        }
        .contentShape(Rectangle())
        .accessibilityAddTraits(r.file == current ? .isSelected : [])
    }
}

// MARK: - Map

struct RouteMap: View {
    /// The planned route. Without one, the map shows only where you ran.
    let route: GPXRoute?
    /// Where you really ran, drawn over the planned route. Empty until you did the workout.
    var ran: [CLLocationCoordinate2D] = []
    var interactive = true
    /// The full map closes with a cross in its top corner.
    var onClose: (() -> Void)?
    /// The workout whose map this is. The full map remembers it while open, so Rondje comes back
    /// to it, following you if you were, after you leave the app or iOS closes it during a run.
    var workoutID: String?
    /// Opens following you, as you left it.
    var startFollowing = false
    /// The small map runs up under the bar at the top: keeps the route below it.
    var topInset: CGFloat = 0
    /// Behind a page: where on the screen the page begins, so the route stays above it.
    var bottomInset: CGFloat = 0
    /// The heights shown under the full map: the planned route's, or else the run's.
    var elevation: GPXRoute?
    /// The heights under the full map, open or folded to one line.
    /// How big the heights pane is: 0 one line, 1 with the chart, 2 with a tall chart.
    @AppStorage("elevationSize") private var elevationSize = 1
    /// Measured once shown. Until then a good guess, so the map does not shift a second time.
    @State private var measuredPanel: CGFloat?
    private var panelHeight: CGFloat {
        guard elevation?.hasElevation == true else { return 0 }
        return measuredPanel ?? ElevationPanel.guess(elevationSize)
    }
    /// Made once, not on every frame.
    private let coords: [CLLocationCoordinate2D]
    /// Lets the compass and scale sit where Rondje puts them, clear of the cross and the status bar.
    @Namespace private var mapScope

    /// The colour of the line you ran: white, clear next to the lime planned route.
    static let ranColor = Color.white

    init(route: GPXRoute?, ran: [CLLocationCoordinate2D] = [], interactive: Bool = true, workoutID: String? = nil,
         startFollowing: Bool = false, topInset: CGFloat = 0, bottomInset: CGFloat = 0, elevation: GPXRoute? = nil,
         onClose: (() -> Void)? = nil) {
        self.route = route
        self.ran = ran
        self.interactive = interactive
        self.workoutID = workoutID
        self.startFollowing = startFollowing
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.elevation = elevation
        self.onClose = onClose
        coords = route?.points.map(\.coordinate) ?? []
    }

    /// Following you, the whole route, or free: where you swiped, zoomed or turned it to.
    enum Mode { case following, whole, free }

    /// It opens on the whole trail; the location button starts following you, turned to where you go.
    @State private var mode: Mode = .whole
    @Environment(\.scenePhase) private var scenePhase
    /// From the moment you leave the app until it is in front again. Set straight from iOS.
    @State private var away = false
    /// Your fingers on the map, seen by Rondje itself. MapKit calls a move "yours" also when it
    /// moved the map by itself, as it does on a real iPhone after you come back to the app.
    @State private var fingers = false
    /// When your fingers last left the map: a swipe glides on for a moment after that.
    @State private var lastLift = Date.distantPast
    @State private var lastLog = Date.distantPast
    /// 3D: tilted like a sat nav, with you below the middle so you see what comes. 2D: from above.
    @State private var tilted = true
    @State private var position: MapCameraPosition = .automatic
    /// Only the full map asks for your location; the small one in the list never does.
    @State private var you: LocationFollower?

    /// Your arrow as drawn now. It glides between GPS fixes, so it and the map move smoothly.
    @State private var marker: Marker?
    @State private var glide = Glide()
    /// What the map really shows, as MapKit reports it.
    @State private var mapHeading: Double = 0
    @State private var lastCamera: MapCamera?
    /// A camera move to you that Rondje is easing in, frame by frame.
    @State private var flight: Flight?
    /// True on frames where Rondje itself places the camera.
    @State private var driving = false

    /// Metres from the camera to the middle of the screen while following. Close, so the route is big.
    private static let distance: Double = 450
    /// Tilt in 3D, in degrees from straight down.
    private static let tilt: Double = 50
    /// In 3D, how far ahead of you the middle of the screen is, so you sit below the middle.
    private static let lookAhead: Double = 85
    private static let flightSeconds: Double = 0.7

    private var wholeRoute: MapCameraPosition { .rect(Self.rect(coords + ran)) }

    /// The map behind a workout's page: as big as the screen, with the route in the open space
    /// from topInset down to bottomInset, both measured from the top of the screen. Its margins are
    /// those of the full map, so growing it only moves the camera; MapKit does not draw past
    /// margins that change while they animate.
    private var behind: Bool { topInset > 0 }
    /// Where the map lies on the screen. MapKit draws to the screen's edges but fits routes in here.
    @State private var mapFrame: CGRect = .zero

    /// Where the map rests: the whole route, or behind a page, the route above the page.
    private var restingPosition: MapCameraPosition {
        guard behind, !interactive, mapFrame.height > 0 else { return wholeRoute }
        let r = Self.rect(coords + ran)
        // The part of the screen MapKit fits a rect into, with the full map's margins. A rect of
        // exactly that shape fills it, so every point of it lands where this works out.
        let viewTop = mapFrame.minY
        let width = max(1, mapFrame.width - 36)
        let height = max(1, mapFrame.maxY - (30 + panelHeight) - viewTop)
        // The open space above the page, where the route should sit.
        let top = topInset
        let bottom = max(top + 1, bottomInset)
        let scale = max(r.size.width / width, r.size.height / (bottom - top))
        let middle = (top + bottom) / 2 - viewTop
        let origin = MKMapPoint(x: r.midX - width / 2 * scale, y: r.midY - middle * scale)
        return .rect(MKMapRect(origin: origin, size: MKMapSize(width: width * scale, height: height * scale)))
    }
    private var followingYou: Bool { mode == .following && marker != nil }

    struct Marker: Equatable {
        var coordinate: CLLocationCoordinate2D
        var heading: Double

        static func == (a: Marker, b: Marker) -> Bool {
            a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
                && a.heading == b.heading
        }
    }

    /// Where the arrow glides from and to. Position moves at an even pace over the time between
    /// two fixes. A turn that comes with a fix turns at the same even pace, so the map never
    /// lurches once a second; a compass turn while standing still eases over half a second.
    struct Glide {
        var from: CLLocationCoordinate2D?
        var to: CLLocationCoordinate2D?
        var start = Date.distantPast
        var seconds: Double = 1
        var headingFrom: Double = 0
        var headingTo: Double = 0
        var headingStart = Date.distantPast
        var headingSeconds: Double = 0.5
        var headingEven = false
        var lastFix: Date?
    }

    struct Flight {
        var from: MapCamera
        var start: Date
    }

    var body: some View {
        Map(position: $position, interactionModes: interactive ? .all : [], scope: mapScope) {
            if coords.count >= 2 {
                MapPolyline(coordinates: coords)
                    .stroke(.black.opacity(0.5), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: coords)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if ran.count >= 2 {
                MapPolyline(coordinates: ran)
                    .stroke(.black.opacity(0.6), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: ran)
                    .stroke(Self.ranColor, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            if let start = coords.first ?? ran.first {
                Annotation("Start", coordinate: start) {
                    Circle()
                        .fill(.white)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(.black, lineWidth: 3))
                }
            }
            // Where you are now, once you allowed it. Shown only, never stored.
            if interactive {
                if let marker {
                    Annotation("", coordinate: marker.coordinate, anchor: .center) {
                        YouArrow(angle: marker.heading - arrowFrame, pitch: arrowPitch, size: arrowSize)
                    }
                    .annotationTitles(.hidden)
                }
            } else {
                UserAnnotation()
            }
        }
        // Flat: with 3D buildings the route could disappear behind them when tilted.
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        // No built-in controls: the compass and scale are placed in the top bar, away from the status bar.
        .mapControls {}
        // Keeps Apple's map credit clear of the rounded screen corner. Set on the map itself,
        // before it runs under the edges, so MapKit lays its credit out inside this margin.
        .safeAreaPadding(.bottom, interactive || behind ? 30 + panelHeight : 0)
        .safeAreaPadding(.horizontal, interactive || behind ? 18 : 0)
        // Only the map runs under the status bar and home indicator; the buttons on top stay clear.
        // The map behind a workout runs up under the status bar too; its page keeps the rest.
        .ignoresSafeArea(edges: interactive || behind ? .all : [])
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            mapFrame = frame
            if !interactive, mode == .whole { position = restingPosition }
        }
        .background {
            if interactive {
                MapTouches { down in
                    if fingers && !down { lastLift = .now }
                    if fingers != down { MapLog.note(down ? "fingers on map" : "fingers off map") }
                    fingers = down
                }
            }
        }
        .onMapCameraChange(frequency: .continuous) { context in
            mapHeading = context.camera.heading
            lastCamera = context.camera
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            // Like Google Maps: any swipe, zoom or turn of your own stops following,
            // until you tap the follow button. The moves Rondje makes itself do not count.
            if position.positionedByUser {
                guard youMoved, !away, UIApplication.shared.applicationState == .active else {
                    // MapKit moved it by itself. While following, the frame loop takes it back.
                    if Date.now.timeIntervalSince(lastLog) > 1 {
                        lastLog = .now
                        MapLog.note("camera moved, not by you (away \(away)): \(mode)")
                    }
                    return
                }
                MapLog.note("camera moved by you: \(mode) -> free")
                mode = .free
                flight = nil
                // A two-finger tilt is a 3D choice too: following keeps it.
                tilted = context.camera.pitch > 5
            }
        }
        .onAppear {
            position = restingPosition
            if behind, you == nil {
                // Ready before the map grows; it only listens once the map is big.
                let follower = LocationFollower()
                follower.prepare()
                you = follower
            }
            if interactive { opened() }
        }
        // The map behind a workout grows into the full map and shrinks back: the same map, so it glides.
        .onChange(of: interactive) {
            if interactive { opened() } else { shrunk() }
        }
        .onChange(of: mode) { old, new in
            MapLog.note("mode \(old) -> \(new)")
            remember()
        }
        .onChange(of: tilted) { remember() }
        // Closed with the cross: nothing to come back to.
        .onDisappear { if interactive, workoutID != nil { MapMemory.clear() } }
        // The run comes in from Health a moment later: make room for it too.
        .onChange(of: ran.count) { if mode == .whole { position = restingPosition } }
        .task(id: interactive) {
            // Runs while the full map is open; SwiftUI stops it when the map closes or shrinks.
            guard interactive else { return }
            let follower = you ?? LocationFollower()
            you = follower
            follower.start()
            defer { follower.stop() }
            while !Task.isCancelled {
                tick()
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        .onChange(of: you?.revision) { newFix() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            MapLog.note("leaving app: \(mode), marker \(marker != nil)")
            away = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            MapLog.note("back in app: \(mode), marker \(marker != nil)")
            away = false
            // Back in the app: carry on following from where the map is.
            if mode == .following { fly() }
        }
        .onChange(of: scenePhase) { _, phase in
            MapLog.note("scene \(phase)")
            // Leaving the app: the three hours to come back start now.
            if phase == .background { remember() }
        }
        // Behind a page the controls are already there, unseen: building them, the height chart
        // most of all, while the map grows would make it stutter.
        .overlay(alignment: .top) {
            if interactive || behind {
                topBar
                    .opacity(interactive ? 1 : 0)
                    .allowsHitTesting(interactive)
                    .accessibilityHidden(!interactive)
            }
        }
        .overlay(alignment: .bottom) {
            if interactive || behind {
                VStack(spacing: 0) {
                    HStack(alignment: .bottom) {
                        // Bottom left, out of the way, just above Apple's map credit.
                        MapCompass(scope: mapScope)
                            .padding(.leading, 16)
                            .padding(.bottom, 30)
                        Spacer(minLength: 0)
                        buttons
                    }
                    if let elevation, elevation.hasElevation {
                        ElevationPanel(route: elevation, size: $elevationSize) { height in
                            // Only once it settles: while you drag, the map stays where it is.
                            var quiet = Transaction()
                            quiet.disablesAnimations = true
                            withTransaction(quiet) { measuredPanel = height }
                        }
                            .padding(.horizontal, 8)
                    }
                }
                .opacity(interactive ? 1 : 0)
                .allowsHitTesting(interactive)
                .accessibilityHidden(!interactive)
            }
        }
        .mapScope(mapScope)
    }

    /// Scale and the location message on the left; the cross on the right, like Apple Maps.
    private var topBar: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                MapScaleView(scope: mapScope)
                if you?.denied == true {
                    Text("Rondje mag je locatie niet zien. Zet het aan in Instellingen, bij Rondje.")
                        .font(.footnote)
                        .padding(12)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.headline.bold())
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                            .mapGlass(active: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Sluit"))
                    .accessibilitySortPriority(1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    /// How tilted the map is, so the arrow can lie flat on it in 3D.
    private var arrowPitch: Double {
        (driving && flight == nil) ? (tilted ? Self.tilt : 0) : (lastCamera?.pitch ?? 0)
    }

    /// Grows a bit when you zoom in and shrinks when you zoom out, so it keeps its size next to
    /// the route instead of covering it far out or looking lost close up.
    private var arrowSize: Double {
        let distance = (driving && flight == nil) ? Self.distance : (lastCamera?.distance ?? Self.distance)
        return min(40, max(14, 30 * (Self.distance / max(distance, 1)).squareRoot()))
    }

    /// What the map shows now: while following, the chosen view; otherwise the real tilt.
    private var showsTilted: Bool {
        followingYou ? tilted : (lastCamera?.pitch ?? 0) > 5
    }

    /// The heading the arrow is drawn against. While Rondje places the camera it knows the exact
    /// heading; otherwise (your fingers, a fly-in) it uses what the map reports.
    private var arrowFrame: Double {
        guard driving, flight == nil, let marker else { return mapHeading }
        return marker.heading
    }

    // MARK: Moving

    /// A new position or direction: glide from where the arrow is drawn now.
    private func newFix() {
        guard let you, let here = you.location?.coordinate else { return }
        let now = Date.now
        guard let marker else {
            // The first fix: put the arrow down where it is, no glide from somewhere else.
            MapLog.note("first location")
            let heading = you.heading ?? 0
            self.marker = Marker(coordinate: here, heading: heading)
            glide = Glide(from: here, to: here, start: now, seconds: 1,
                          headingFrom: heading, headingTo: heading, headingStart: now, lastFix: now)
            if mode == .following { fly() }
            return
        }
        let moved = glide.to?.latitude != here.latitude || glide.to?.longitude != here.longitude
        if moved {
            // About one fix per second: glide over as long as the last gap took, so it never stops.
            let gap = glide.lastFix.map { now.timeIntervalSince($0) } ?? 1
            glide.lastFix = now
            glide.from = marker.coordinate
            glide.to = here
            glide.start = now
            glide.seconds = min(max(gap, 0.3), 1.5)
        }
        if let heading = you.heading, heading != glide.headingTo {
            glide.headingFrom = marker.heading
            glide.headingTo = heading
            glide.headingStart = now
            glide.headingSeconds = moved ? glide.seconds : 0.5
            glide.headingEven = moved
        }
    }

    /// One frame: move the arrow a little, and the camera with it while following.
    private func tick() {
        guard let to = glide.to else { return }
        let now = Date.now
        let t = min(1, now.timeIntervalSince(glide.start) / glide.seconds)
        let from = glide.from ?? to
        let coordinate = CLLocationCoordinate2D(latitude: from.latitude + (to.latitude - from.latitude) * t,
                                                longitude: from.longitude + (to.longitude - from.longitude) * t)
        let h = min(1, now.timeIntervalSince(glide.headingStart) / glide.headingSeconds)
        let heading = Self.turn(glide.headingFrom, toward: glide.headingTo,
                                by: glide.headingEven ? h : 1 - (1 - h) * (1 - h))
        let next = Marker(coordinate: coordinate, heading: heading)
        if next != marker { marker = next }

        // Your fingers win.
        let drives = mode == .following && !fingers && !(position.positionedByUser && youMoved)
        if driving != drives {
            MapLog.note("camera \(drives ? "follows you" : "left alone") (mode \(mode), yours \(position.positionedByUser))")
            driving = drives
        }
        guard drives else { return }

        var camera = camera(for: next)
        if let flight {
            // Ease in from where the map was, toward you as you move. Rondje sets the pace,
            // so MapKit's own animation can never cut in and make it jump.
            let k = now.timeIntervalSince(flight.start) / Self.flightSeconds
            if k < 1 {
                camera = Self.blend(flight.from, camera, 1 - (1 - k) * (1 - k))
            } else {
                self.flight = nil
            }
        }
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { position = .camera(camera) }
    }

    /// The camera for following you: turned to where you go, in 2D or 3D.
    private func camera(for m: Marker) -> MapCamera {
        let look = m.heading
        let center = tilted ? Self.point(from: m.coordinate, heading: look, metres: Self.lookAhead) : m.coordinate
        return MapCamera(centerCoordinate: center, distance: Self.distance, heading: look,
                         pitch: tilted ? Self.tilt : 0)
    }

    /// Eases from wherever the map is now straight to you. Never via the route.
    private func fly() {
        guard let marker else { return }
        let from = lastCamera ?? camera(for: marker)
        flight = Flight(from: from, start: .now)
        // After your own swipe MapKit counts the position as yours, and the frame loop keeps off it.
        // Put the map back where it is, as Rondje's, so the fly-in starts right here.
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { position = .camera(from) }
    }

    /// The map moves because of you: your fingers are on it, or just left it and it glides on.
    private var youMoved: Bool {
        fingers || Date.now.timeIntervalSince(lastLift) < 3
    }

    /// Now the full map.
    private func opened() {
        // Glide from the route above the page to the whole route in the middle.
        if mode == .whole { withAnimation(.smooth(duration: 0.5)) { position = wholeRoute } }
        if startFollowing {
            // Back from leaving the app: follow again as soon as your location is in.
            mode = .following
            tilted = MapMemory.recent?.tilted ?? true
        }
        remember()
    }

    /// Back to the picture behind the workout: the whole route, and nothing to come back to.
    private func shrunk() {
        if workoutID != nil { MapMemory.clear() }
        mode = .whole
        flight = nil
        driving = false
        withAnimation(.smooth(duration: 0.5)) { position = restingPosition }
    }

    /// Notes that this map is open, and whether it follows you.
    private func remember() {
        guard interactive, let workoutID else { return }
        MapMemory.save(workoutID, following: mode == .following, tilted: tilted)
    }

    /// Stops following and lays the map flat, north up, with you in the middle, to look around.
    private func lookAround() {
        mode = .free
        flight = nil
        tilted = false
        let center = marker?.coordinate ?? lastCamera?.centerCoordinate
        guard let center else { return }
        let camera = MapCamera(centerCoordinate: center, distance: lastCamera?.distance ?? Self.distance,
                               heading: 0, pitch: 0)
        withAnimation { position = .camera(camera) }
    }

    /// Part of the way from one camera to another. The zoom changes evenly in steps you can see,
    /// and the heading turns the short way round.
    private static func blend(_ a: MapCamera, _ b: MapCamera, _ k: Double) -> MapCamera {
        let distance = exp(log(max(a.distance, 1)) + (log(max(b.distance, 1)) - log(max(a.distance, 1))) * k)
        return MapCamera(
            centerCoordinate: CLLocationCoordinate2D(
                latitude: a.centerCoordinate.latitude + (b.centerCoordinate.latitude - a.centerCoordinate.latitude) * k,
                longitude: a.centerCoordinate.longitude + (b.centerCoordinate.longitude - a.centerCoordinate.longitude) * k),
            distance: distance,
            heading: turn(a.heading, toward: b.heading, by: k),
            pitch: a.pitch + (b.pitch - a.pitch) * k)
    }

    /// Part of the way from one heading to another, the short way round.
    private static func turn(_ a: Double, toward b: Double, by k: Double) -> Double {
        let diff = (b - a + 540).truncatingRemainder(dividingBy: 360) - 180
        return (a + diff * k + 360).truncatingRemainder(dividingBy: 360)
    }

    /// The point some metres away in a direction. Fine for the short distances on a run.
    private static func point(from c: CLLocationCoordinate2D, heading: Double, metres: Double) -> CLLocationCoordinate2D {
        let rad = heading * .pi / 180
        let north = cos(rad) * metres, east = sin(rad) * metres
        return CLLocationCoordinate2D(latitude: c.latitude + north / 111_320,
                                      longitude: c.longitude + east / (111_320 * cos(c.latitude * .pi / 180)))
    }

    // MARK: Buttons

    // Big and within thumb reach while running. Lit means: this is what the map shows now.
    private var buttons: some View {
        VStack(spacing: 12) {
            // Like Apple Maps, the button says what you switch to.
            let isTilted = showsTilted
            mapButton(isTilted ? "2D" : "3D", text: true, label: "3D-weergave", active: false,
                      value: isTilted ? "Aan" : "Uit") {
                tilted = !isTilted
                if followingYou {
                    fly()
                } else if let lastCamera {
                    // Tilt or flatten the map where it is. It is no longer the plain whole route then.
                    var camera = lastCamera
                    camera.pitch = tilted ? Self.tilt : 0
                    if mode == .whole { mode = .free }
                    withAnimation { position = .camera(camera) }
                }
            }
            mapButton("point.topleft.down.to.point.bottomright.curvepath", label: "Hele route",
                      // Also while waiting for your first fix, because then the map shows the route.
                      active: mode == .whole || (mode == .following && marker == nil)) {
                mode = .whole
                flight = nil
                withAnimation { position = wholeRoute }
            }
            // Two states, easy while running. Lit: follows you in 3D, turned to where you go.
            // Tap to look around freely in 2D, north up, from where you are. Tap again to follow.
            // Like Apple Maps: a plain outline arrow while free, the arrow with a line while following.
            mapButton(followingYou ? "location.north.line.fill" : "location",
                      label: "Volg mij", active: followingYou) {
                if followingYou {
                    lookAround()
                } else {
                    mode = .following
                    tilted = true
                    fly()
                }
            }
        }
        .padding(.trailing, 16)
        .padding(.bottom, 16)
    }

    /// A round map button with an SF Symbol, or with short text like "3D".
    private func mapButton(_ symbol: String, text: Bool = false, label: LocalizedStringKey, active: Bool,
                           value: LocalizedStringKey? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if text {
                    Text(verbatim: symbol).font(.title3.bold())
                } else {
                    Image(systemName: symbol).font(.title2.bold())
                }
            }
            .foregroundStyle(active ? .black : .primary)
            .frame(width: 60, height: 60)
            .mapGlass(active: active)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        // Voice Control: also answer to the text you see on the button, like "3D".
        .accessibilityInputLabels(text ? [Text(verbatim: symbol), Text(label)] : [Text(label)])
        .accessibilityValue(value.map { Text($0) } ?? Text(verbatim: ""))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// The route with some room around it.
    static func rect(_ coords: [CLLocationCoordinate2D]) -> MKMapRect {
        let points = coords.map(MKMapPoint.init)
        guard let first = points.first else { return .world }
        var r = MKMapRect(origin: first, size: MKMapSize(width: 0, height: 0))
        for p in points.dropFirst() { r = r.union(MKMapRect(origin: p, size: MKMapSize(width: 0, height: 0))) }
        let pad = max(r.size.width, r.size.height) * 0.15 + 200
        return r.insetBy(dx: -pad, dy: -pad)
    }
}

extension View {
    /// Round map button background: Liquid Glass on iOS 26 and later, lime when it is on.
    /// Older iOS gets a blurred circle.
    @ViewBuilder
    func mapGlass(active: Bool) -> some View {
        if #available(iOS 26, *) {
            glassEffect(active ? .regular.tint(Theme.accent).interactive() : .regular.interactive(), in: .circle)
        } else {
            background(active ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
        }
    }
}

/// You on the map: an arrow pointing where you go, like in a sat nav.
struct YouArrow: View {
    /// Degrees, clockwise from straight up on the screen.
    let angle: Double
    /// How tilted the map is: the arrow lies down on it by the same amount, in perspective.
    var pitch: Double = 0
    /// Height of the arrow in points; smaller when you zoom out.
    var size: Double = 30

    /// The darker side of the arrow, seen when it lies down in 3D.
    private static let side = Color(red: 0.32, green: 0.48, blue: 0)

    var body: some View {
        // In 3D the arrow lies on the map and gets a little thickness, like a sat nav arrow.
        let thickness = Int((size / 7 * sin(pitch * .pi / 180)).rounded())
        ZStack {
            ForEach(0..<max(thickness, 0), id: \.self) { i in
                arrow(Self.side).offset(y: CGFloat(thickness - i))
            }
            arrow(Theme.accent)
        }
        // A thin dark edge around the whole arrow, so it stands out on any map colour.
        .compositingGroup()
        .shadow(color: .black, radius: 0, x: 1.2, y: 0)
        .shadow(color: .black, radius: 0, x: -1.2, y: 0)
        .shadow(color: .black, radius: 0, x: 0, y: 1.2)
        .shadow(color: .black, radius: 0, x: 0, y: -1.2)
        .shadow(color: .black.opacity(0.45), radius: 4, y: 3)
        .frame(width: size * 1.5, height: size * 1.5)
        .accessibilityLabel(Text("Jij"))
    }

    private func arrow(_ color: Color) -> some View {
        Image(systemName: "location.north.fill")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(color)
            .rotationEffect(.degrees(angle))
            .rotation3DEffect(.degrees(pitch), axis: (x: 1, y: 0, z: 0), perspective: 0.35)
    }
}

/// Your position and direction while the full map is open. Shown only, never stored.
/// While you run, the direction is where you are going, so it also works with the phone in a pocket.
/// Standing still, it is where the phone points. Nothing starts until start() is called.
@MainActor
@Observable
final class LocationFollower: NSObject, CLLocationManagerDelegate {
    private(set) var location: CLLocation?
    /// Smoothed, in degrees, so the map turns calmly instead of twitching.
    private(set) var heading: Double?
    /// Goes up with every new position or direction, so the map starts a new glide toward it.
    private(set) var revision = 0
    /// True when you said no to location for Rondje.
    private(set) var denied = false

    private var manager: CLLocationManager?
    private var compass: Double?
    /// Only between start() and stop(): a permission change must not start the GPS by itself.
    private var wanted = false
    /// What the phone allows, as told to the delegate. Asking for it directly can hold up the
    /// screen for a moment, which shows as a stutter when the map grows.
    private var status: CLAuthorizationStatus?

    /// Makes the location manager ahead of time, so starting later is instant. Starts nothing.
    func prepare() {
        guard manager == nil else { return }
        let m = CLLocationManager()
        m.delegate = self
        m.desiredAccuracy = kCLLocationAccuracyBest
        m.activityType = .fitness
        m.headingFilter = 5
        manager = m
    }

    func start() {
        wanted = true
        prepare()
        guard let m = manager else { return }
        switch status {
        case nil:
            // The delegate hears the permission in a moment and starts then.
            break
        case .notDetermined:
            m.requestWhenInUseAuthorization()
        case .denied, .restricted:
            denied = true
        default:
            m.startUpdatingLocation()
            m.startUpdatingHeading()
        }
    }

    func stop() {
        wanted = false
        manager?.stopUpdatingLocation()
        manager?.stopUpdatingHeading()
    }

    /// Moves the heading part of the way to the new direction, along the short way round.
    /// Small wobbles are ignored.
    private func steer(to target: Double, share: Double) -> Bool {
        guard let current = heading else { heading = target; return true }
        let diff = (target - current + 540).truncatingRemainder(dividingBy: 360) - 180
        guard abs(diff) >= 3 else { return false }
        heading = (current + diff * share + 360).truncatingRemainder(dividingBy: 360)
        return true
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last,
              last.horizontalAccuracy >= 0, last.timestamp.timeIntervalSinceNow > -10 else { return }
        Task { @MainActor in
            guard self.wanted else { return }
            if let current = self.location {
                // A much worse fix than the one we have is a GPS hiccup, unless ours is getting old.
                if last.horizontalAccuracy > max(50, 2 * current.horizontalAccuracy),
                   current.timestamp.timeIntervalSinceNow > -5 { return }
            } else if last.horizontalAccuracy > 100 {
                return // wait for a decent first fix instead of swooping in from far away
            }
            self.location = last
            // Faster than walking: use the direction you move in.
            if last.speed > 1.5, last.course >= 0 {
                _ = self.steer(to: last.course, share: 0.6)
            } else if let c = self.compass {
                _ = self.steer(to: c, share: 0.5)
            }
            self.revision += 1
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            guard self.wanted else { return }
            self.compass = value
            if (self.location?.speed ?? 0) <= 1.5, self.steer(to: value, share: 0.35) {
                self.revision += 1
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.status = status
            self.denied = status == .denied || status == .restricted
            guard self.wanted else { return }
            if status == .notDetermined { manager.requestWhenInUseAuthorization(); return }
            guard status == .authorizedWhenInUse || status == .authorizedAlways else { return }
            manager.startUpdatingLocation()
            manager.startUpdatingHeading()
        }
    }
}

// MARK: - Elevation profile

/// The heights along the route, in a pane at the bottom of the full map, like the ones in Maps:
/// drag its grip up or down between one line, the chart, and a tall chart. A tap on the line
/// switches between one line and the chart. Its bottom corners follow the screen's.
struct ElevationPanel: View {
    let route: GPXRoute
    @Binding var size: Int
    /// The pane's height once it settles, so the map can keep its route clear of it.
    var settled: (CGFloat) -> Void = { _ in }

    @State private var drag: CGFloat = 0
    @State private var dragging = false

    /// The chart's height at each size.
    static let charts: [CGFloat] = [0, 96, 240]

    /// The pane's height at a size before it has been measured: grip, line and chart.
    static func guess(_ size: Int) -> CGFloat {
        let chart = charts[min(max(size, 0), charts.count - 1)]
        return 58 + (chart > 0 ? chart + 10 : 0)
    }

    var body: some View {
        let base = Self.charts[min(max(size, 0), Self.charts.count - 1)]
        // Follows your finger, with some give past the smallest and largest size.
        let raw = base - drag
        let top = Self.charts.last ?? 0
        let chart = raw > top ? top + (raw - top) * 0.25 : max(0, raw)

        VStack(alignment: .leading, spacing: 10) {
            Capsule()
                .fill(.secondary.opacity(0.6))
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.top, 7)
                .accessibilityHidden(true)
            Button {
                withAnimation(.snappy) { size = size == 0 ? 1 : 0 }
            } label: {
                HStack(spacing: 14) {
                    Label("Hoogte", systemImage: "mountain.2.fill")
                        .font(.subheadline.bold())
                    Spacer(minLength: 0)
                    Label {
                        Text(verbatim: "\(Int(route.climb.rounded())) m")
                    } icon: {
                        Image(systemName: "arrow.up.right")
                    }
                    Label {
                        Text(verbatim: "\(Int(route.descent.rounded())) m")
                    } icon: {
                        Image(systemName: "arrow.down.right")
                    }
                }
                .font(.subheadline)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if chart > 2 {
                ElevationProfile(route: route)
                    .frame(height: chart)
                    .opacity(min(1, chart / 60))
                    .clipped()
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .background {
            Self.shape.fill(.regularMaterial)
                // Down to just above the screen's edge, so its corners sit in the screen's.
                .padding(.bottom, 8)
                .ignoresSafeArea(edges: .bottom)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    dragging = true
                    drag = value.translation.height
                }
                .onEnded { value in
                    // Where the pane would end with the flick's speed, then the nearest size.
                    let aim = base - value.predictedEndTranslation.height
                    let nearest = Self.charts.indices.min { abs(Self.charts[$0] - aim) < abs(Self.charts[$1] - aim) } ?? size
                    withAnimation(.snappy) {
                        size = nearest
                        drag = 0
                    }
                    dragging = false
                }
        )
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            if !dragging { settled(height) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Hoogte"))
        .accessibilityValue(Text("\(Int(route.climb.rounded())) meter omhoog, \(Int(route.descent.rounded())) meter omlaag", comment: "Elevation panel, for VoiceOver"))
        .accessibilityHint(Text("Veeg omhoog of omlaag om de grafiek groter of kleiner te maken"))
        .accessibilityAdjustableAction { direction in
            withAnimation(.snappy) {
                switch direction {
                case .increment: size = min(size + 1, Self.charts.count - 1)
                case .decrement: size = max(size - 1, 0)
                @unknown default: break
                }
            }
        }
    }

    /// Fixed corners at the top; at the bottom, on iOS 26 and later, the screen's own rounding.
    static var shape: AnyShape {
        if #available(iOS 26, *) {
            AnyShape(ConcentricRectangle(uniformTopCorners: .fixed(26),
                                         uniformBottomCorners: .concentric(minimum: .fixed(26))))
        } else {
            AnyShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }
}

struct ElevationProfile: View {
    let route: GPXRoute

    var body: some View {
        let points = route.profile()
        let low = points.map(\.elevation).min() ?? 0
        let high = points.map(\.elevation).max() ?? 0
        // Some room above and below, so a flat route does not look like a mountain.
        let floor = (low - max(10, (high - low) * 0.15)).rounded(.down)
        let top = (high + max(10, (high - low) * 0.1)).rounded(.up)
        Chart {
            ForEach(points, id: \.km) { p in
                AreaMark(x: .value("km", p.km), yStart: .value("Laag", floor), yEnd: .value("Hoogte", p.elevation))
                    .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.45), Theme.accent.opacity(0.05)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("km", p.km), y: .value("Hoogte", p.elevation))
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
        }
        .chartYScale(domain: floor...top)
        .chartXScale(domain: 0...max(route.km, 0.1))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { v in
                AxisGridLine()
                AxisValueLabel { if let km = v.as(Double.self) { Text(verbatim: "\(Int(km.rounded())) km") } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine()
                AxisValueLabel { if let m = v.as(Double.self) { Text(verbatim: "\(Int(m)) m") } }
            }
        }
        .accessibilityLabel(Text("Hoogteprofiel, \(Int(route.climb.rounded())) meter omhoog"))
    }
}
