import Charts
import MapKit
import SwiftUI
import UniformTypeIdentifiers

// The route part of a workout: add a GPX file, see it on a map with its climbs,
// and use its distance for the workout.

struct RouteSection: View {
    let workout: PlannedWorkout
    let eventName: String
    /// Sets the workout's distance to this many km. Nil when the workout is more than one plain run.
    let useDistance: ((Double) -> Void)?

    @Environment(ScheduleStore.self) private var store
    @Environment(Planner.self) private var planner
    @State private var route: GPXRoute?
    @State private var picking = false
    @State private var fullMap = false

    private static let gpx = UTType(filenameExtension: "gpx", conformingTo: .xml) ?? .xml

    var body: some View {
        Section {
            if let route {
                // Still in the list, so scrolling the page does not move the map. Tap for the full map.
                Button { fullMap = true } label: {
                    RouteMap(route: route, interactive: false)
                        .frame(height: 260)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.footnote.bold())
                                .padding(9)
                                .background(.ultraThinMaterial, in: Circle())
                                .padding(10)
                        }
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .accessibilityLabel(Text("Kaart met je route"))
                .accessibilityHint(Text("Opent de kaart op het hele scherm"))
                .fullScreenCover(isPresented: $fullMap) {
                    NavigationStack {
                        RouteMap(route: route, interactive: true)
                            .ignoresSafeArea(edges: .bottom)
                            .onAppear {
                                // Running with the map open: keep the screen on.
                                UIApplication.shared.isIdleTimerDisabled = true
                            }
                            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
                            .navigationTitle(route.name ?? String(localized: "Route"))
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Klaar") { fullMap = false }
                                }
                            }
                    }
                }
                stats(route)
                if route.hasElevation {
                    ElevationProfile(route: route)
                        .frame(height: 130)
                        .padding(.vertical, 6)
                }
                if let useDistance, let km = Self.rounded(route.km), km != currentKm {
                    Button {
                        useDistance(km)
                    } label: {
                        Label("Gebruik \(DoneRun.kmText(km)) als afstand", systemImage: "ruler")
                    }
                }
                Button("Kies een andere GPX", systemImage: "arrow.triangle.2.circlepath") { picking = true }
                Button("Haal route weg", systemImage: "trash", role: .destructive) { setRoute(nil) }
            } else {
                Button("Voeg een GPX-route toe", systemImage: "map") { picking = true }
            }
        } header: {
            Text("Route")
        } footer: {
            Text("Je ziet de route hier, niet op je Watch. Apple laat apps geen route naar Workout sturen.")
        }
        .task(id: workout.route) {
            route = workout.route.flatMap(RouteFiles.load)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [Self.gpx, .xml]) { result in
            do {
                setRoute(try RouteFiles.add(from: result.get()))
            } catch {
                planner.message = Message(title: String(localized: "Route lukt niet"), text: error.localizedDescription)
            }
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
                .font(.system(.title3, design: .rounded).bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func setRoute(_ name: String?) {
        do {
            try store.setRoute(name, for: workout.id, in: eventName)
        } catch {
            planner.message = Message(title: String(localized: "Route lukt niet"), text: error.localizedDescription)
        }
    }
}

// MARK: - Map

struct RouteMap: View {
    let route: GPXRoute
    var interactive = true
    /// Made once, not on every frame.
    private let coords: [CLLocationCoordinate2D]

    init(route: GPXRoute, interactive: Bool = true) {
        self.route = route
        self.interactive = interactive
        coords = route.points.map(\.coordinate)
    }

    /// Following you, the whole route, or free: where you swiped, zoomed or turned it to.
    enum Mode { case following, whole, free }
    /// How the map follows you. Ahead: tilted like a sat nav, turned to where you go, with you
    /// below the middle so you see what comes. North: flat from above, north up.
    enum Style { case ahead, north }

    @State private var mode: Mode = .following
    @State private var style: Style = .ahead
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
    /// Tilt while looking ahead, in degrees from straight down.
    private static let tilt: Double = 50
    /// How far ahead of you the middle of the screen is while looking ahead, so you sit below the middle.
    private static let lookAhead: Double = 85
    private static let flightSeconds: Double = 0.7

    private var wholeRoute: MapCameraPosition { .rect(Self.rect(coords)) }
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
        Map(position: $position, interactionModes: interactive ? .all : []) {
            MapPolyline(coordinates: coords)
                .stroke(.black.opacity(0.5), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: coords)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            if let start = coords.first {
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
                        YouArrow(angle: marker.heading - arrowFrame)
                    }
                    .annotationTitles(.hidden)
                }
            } else {
                UserAnnotation()
            }
        }
        // Flat: with 3D buildings the route could disappear behind them when tilted.
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .mapControls {
            if interactive {
                MapCompass()
                MapScaleView()
            }
        }
        .onMapCameraChange(frequency: .continuous) { context in
            mapHeading = context.camera.heading
            lastCamera = context.camera
        }
        .onMapCameraChange(frequency: .onEnd) {
            // Like Google Maps: any swipe, zoom or turn of your own stops following,
            // until you tap the follow button. The moves Rondje makes itself do not count.
            if position.positionedByUser {
                mode = .free
                flight = nil
            }
        }
        .onAppear { position = wholeRoute }
        .task {
            // Runs while the full map is open; SwiftUI stops it when the map closes.
            guard interactive else { return }
            let follower = LocationFollower()
            you = follower
            follower.start()
            defer { follower.stop() }
            while !Task.isCancelled {
                tick()
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        .onChange(of: you?.revision) { newFix() }
        .overlay(alignment: .bottomTrailing) {
            if interactive { buttons }
        }
        .overlay(alignment: .top) {
            if interactive, you?.denied == true {
                Text("Rondje mag je locatie niet zien. Zet het aan in Instellingen, bij Rondje.")
                    .font(.footnote)
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .padding()
            }
        }
    }

    /// The heading the arrow is drawn against. While Rondje places the camera it knows the exact
    /// heading; otherwise (your fingers, a fly-in) it uses what the map reports.
    private var arrowFrame: Double {
        guard driving, flight == nil, let marker else { return mapHeading }
        return style == .ahead ? marker.heading : 0
    }

    // MARK: Moving

    /// A new position or direction: glide from where the arrow is drawn now.
    private func newFix() {
        guard let you, let here = you.location?.coordinate else { return }
        let now = Date.now
        guard let marker else {
            // The first fix: put the arrow down where it is, no glide from somewhere else.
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
        let drives = mode == .following && !position.positionedByUser
        if driving != drives { driving = drives }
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

    /// The camera for following you in the current style.
    private func camera(for m: Marker) -> MapCamera {
        switch style {
        case .ahead:
            MapCamera(centerCoordinate: Self.point(from: m.coordinate, heading: m.heading, metres: Self.lookAhead),
                      distance: Self.distance, heading: m.heading, pitch: Self.tilt)
        case .north:
            MapCamera(centerCoordinate: m.coordinate, distance: Self.distance, heading: 0, pitch: 0)
        }
    }

    /// Eases from wherever the map is now straight to you. Never via the route.
    private func fly() {
        guard let marker else { return }
        flight = Flight(from: lastCamera ?? camera(for: marker), start: .now)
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
            mapButton("Hele route", "point.topleft.down.to.point.bottomright.curvepath",
                      // Also while waiting for your first fix, because then the map shows the route.
                      active: mode == .whole || (mode == .following && marker == nil)) {
                mode = .whole
                flight = nil
                withAnimation { position = wholeRoute }
            }
            // Tap to follow you again, in the style you had. Tap while following to switch
            // between looking ahead and north up.
            mapButton("Volg mij", style == .north ? "location.north.fill" : "location.north.line.fill",
                      active: followingYou,
                      value: followingYou ? (style == .north ? "Noorden boven" : "Kijk vooruit") : nil) {
                if followingYou {
                    style = style == .ahead ? .north : .ahead
                } else {
                    mode = .following
                }
                fly()
            }
        }
        .padding(.trailing, 16)
        .padding(.bottom, 40)
    }

    private func mapButton(_ title: LocalizedStringKey, _ icon: String, active: Bool,
                           value: LocalizedStringKey? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title2.bold())
                .foregroundStyle(active ? .black : .primary)
                .frame(width: 60, height: 60)
                .background(active ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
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

/// You on the map: an arrow pointing where you go, like in a sat nav.
struct YouArrow: View {
    /// Degrees, clockwise from straight up on the screen.
    let angle: Double

    var body: some View {
        ZStack {
            Circle()
                .fill(.black.opacity(0.85))
                .frame(width: 40, height: 40)
                .overlay(Circle().stroke(.white, lineWidth: 3))
            Image(systemName: "location.north.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.accent)
                .rotationEffect(.degrees(angle))
        }
        .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
        .accessibilityLabel(Text("Jij"))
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

    func start() {
        wanted = true
        let m = manager ?? CLLocationManager()
        if manager == nil {
            m.delegate = self
            m.desiredAccuracy = kCLLocationAccuracyBest
            m.activityType = .fitness
            m.headingFilter = 5
            manager = m
        }
        switch m.authorizationStatus {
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
            self.denied = status == .denied || status == .restricted
            guard self.wanted, status == .authorizedWhenInUse || status == .authorizedAlways else { return }
            manager.startUpdatingLocation()
            manager.startUpdatingHeading()
        }
    }
}

// MARK: - Elevation profile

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
