import CoreLocation
import MapKit
import SwiftUI

/// The route on a map, with you on it, flat from above. While it follows you, the map turns to where you
/// run, with you a little below the middle so you see what comes. Drag to look around; the crown zooms,
/// also while it follows you.
///
/// Your arrow and the map glide from one GPS fix to the next, about 30 times a second, without a SwiftUI
/// animation in between: an animation would hold the map, so a drag would first only stop it.
struct RouteWatchView: View {
    @Environment(RouteReceiver.self) private var receiver
    @State private var position: MapCameraPosition = .automatic
    @State private var you = WatchLocation()
    @State private var following = true
    @State private var showList = false
    /// True once Rondje has looked for your location for a few seconds without finding it.
    @State private var searchingLong = false

    /// The simulator often has no location at all; the search message would only be in the way there.
    private static let saysWhenSearching: Bool = {
        #if targetEnvironment(simulator)
        return false
        #else
        return true
        #endif
    }()

    /// How far away the camera is while following; the crown changes it.
    @State private var distance: Double = 700
    /// Your arrow as drawn now: where you are and which way you go, gliding between fixes.
    @State private var marker: Marker?
    @State private var glide = Glide()
    /// A move to you that Rondje eases in, frame by frame, when you tap follow me.
    @State private var flight: Flight?
    /// What the map shows now, as MapKit reports it.
    @State private var lastCamera: MapCamera?
    /// The distance Rondje itself last gave the map, to tell a turn of the crown from its own moves.
    @State private var setDistance: Double?

    private static let flightSeconds: Double = 0.8

    struct Marker: Equatable {
        var coordinate: CLLocationCoordinate2D
        var heading: Double

        static func == (a: Marker, b: Marker) -> Bool {
            a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
                && a.heading == b.heading
        }
    }

    /// Where the arrow glides from and to. The position moves evenly over the time between two fixes;
    /// a turn that comes with a fix turns at the same even pace. A compass turn eases over half a second.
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
        NavigationStack {
            if let route = receiver.route {
                // Only the map: no title. The time stays, the Watch always shows it.
                map(route)
                    .toolbar {
                        // Your coming workouts with a route, to look at another one.
                        ToolbarItem(placement: .topBarLeading) {
                            Button { showList = true } label: {
                                Image(systemName: "list.bullet")
                            }
                            .accessibilityLabel(Text("Andere training"))
                        }
                    }
                    .sheet(isPresented: $showList) { workoutList }
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        Image(systemName: "map")
                            .font(.title2)
                            .foregroundStyle(WatchTheme.lime)
                        Text("Geen route")
                            .font(.headline)
                        Text("Voeg op je iPhone een GPX-route toe aan een training. De routes van je komende trainingen staan dan hier.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .navigationTitle("Rondje")
            }
        }
        // Shown only, never stored: your location is used on this screen and nowhere else.
        .onAppear { you.start() }
        .onDisappear { you.stop() }
        .onChange(of: you.location) { newFix() }
        .onChange(of: you.compass) { compassTurned() }
        .task {
            // Runs while the map is on screen; SwiftUI stops it when the app goes away.
            while !Task.isCancelled {
                tick()
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    /// Your coming workouts with a route. The map shows the one you tap.
    private var workoutList: some View {
        List(receiver.routes) { r in
            Button {
                // The next one is the default: picking it again goes back to following the plan.
                receiver.pick(r.id == receiver.routes.first?.id ? nil : r.id)
                showList = false
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: r.workout)
                            .font(.headline)
                        Text(verbatim: [r.date.map { $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }, r.title]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if r.id == receiver.route?.id {
                        Image(systemName: "checkmark")
                            .foregroundStyle(WatchTheme.lime)
                            .accessibilityLabel(Text("Gekozen"))
                    }
                }
            }
        }
        .navigationTitle("Trainingen")
    }

    private func map(_ route: RouteReceiver.Route) -> some View {
        Map(position: $position) {
            MapPolyline(coordinates: route.coordinates)
                .stroke(.black.opacity(0.5), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: route.coordinates)
                .stroke(WatchTheme.lime, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            if let start = route.coordinates.first {
                Annotation("Start", coordinate: start) {
                    Circle()
                        .fill(.white)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(.black, lineWidth: 2.5))
                }
                .annotationTitles(.hidden)
            }
            // You: a white arrow, clear on the lime route, pointing where you go.
            if let marker {
                Annotation("", coordinate: marker.coordinate, anchor: .center) {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                        .shadow(color: .black, radius: 0, x: -1, y: -1)
                        .shadow(color: .black, radius: 0, x: 1, y: -1)
                        .shadow(color: .black, radius: 0, x: -1, y: 1)
                        .rotationEffect(.degrees(marker.heading - (lastCamera?.heading ?? 0)))
                        .accessibilityLabel(Text("Jij"))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .mapControls {}
        // Following without a location: say why, instead of a map that seems to ignore the button.
        // Not allowed: right away. Still searching: only after a few seconds, small at the bottom,
        // as GPS usually finds you before that.
        .overlay(alignment: .bottom) {
            if following && marker == nil && (you.denied || (searchingLong && Self.saysWhenSearching)) {
                Text(you.denied
                     ? "Rondje mag je locatie niet zien. Zet het aan in Instellingen op je Watch, bij Privacy."
                     : "Je locatie zoeken…")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.75), in: Capsule())
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                    .transition(.opacity)
            }
        }
        .task(id: marker == nil) {
            searchingLong = false
            guard marker == nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { withAnimation { searchingLong = true } }
        }
        // It opens on the whole route and flies to you once your location is known.
        .onAppear { position = .rect(Self.rect(route.coordinates)) }
        // Another workout from the list: show its whole route, that is what you want to see.
        .onChange(of: route.id) { showWhole(route) }
        .onMapCameraChange(frequency: .continuous) { context in
            lastCamera = context.camera
            // While following, Rondje sets the distance every frame. A different one is the crown:
            // keep following at that zoom.
            if following, flight == nil, let setDistance,
               abs(context.camera.distance - setDistance) / setDistance > 0.02 {
                distance = min(max(context.camera.distance, 150), 6000)
                self.setDistance = distance
            }
        }
        // A drag, however small, is you looking around: the map is yours at once and stays as it is.
        .simultaneousGesture(
            DragGesture(minimumDistance: 4)
                .onChanged { _ in
                    if following {
                        setFollowing(false)
                        flight = nil
                    }
                }
        )
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                // The whole route only while you look around on your own, like in Apple Maps.
                if !following {
                    Button {
                        showWhole(route)
                    } label: {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    }
                    .accessibilityLabel(Text("Hele route"))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
                Spacer()
                // Follow me: always there, lime while it follows you, like on the iPhone. Tapping it while
                // it follows lets go: the map stays where it is, to look around.
                Button {
                    if following {
                        setFollowing(false)
                        flight = nil
                    } else {
                        followYou()
                    }
                } label: {
                    Image(systemName: following ? "location.north.line.fill" : "location")
                        .foregroundStyle(following ? .black : .white)
                }
                .tint(following ? WatchTheme.lime : nil)
                .accessibilityLabel(Text("Volg mij"))
                .accessibilityAddTraits(following ? .isSelected : [])
            }
        }
    }

    // MARK: Moving

    /// Switches following on or off with a short animation, so the buttons fade and grow in and out
    /// instead of popping. The map itself is moved frame by frame, untouched by this animation.
    private func setFollowing(_ on: Bool) {
        guard following != on else { return }
        withAnimation(.smooth(duration: 0.3)) { following = on }
    }

    private func followYou() {
        setFollowing(true)
        startFlight()
    }

    private func showWhole(_ route: RouteReceiver.Route) {
        setFollowing(false)
        flight = nil
        withAnimation(.easeInOut(duration: 0.5)) { position = .rect(Self.rect(route.coordinates)) }
    }

    /// Eases from wherever the map is now to you, over a moment, instead of jumping.
    private func startFlight() {
        guard marker != nil else { return }
        if let lastCamera { flight = Flight(from: lastCamera, start: .now) }
    }

    /// Running or walking fast enough for GPS to know your direction.
    private var moving: Bool {
        guard let here = you.location else { return false }
        return here.course >= 0 && here.speed > 1
    }

    /// A new position: glide from where the arrow is drawn now.
    private func newFix() {
        guard let here = you.location?.coordinate else { return }
        let now = Date.now
        let course = moving ? you.location?.course : nil
        guard let marker else {
            // The first fix: put the arrow down, and fly to it when following.
            let heading = course ?? you.compass ?? 0
            self.marker = Marker(coordinate: here, heading: heading)
            glide = Glide(from: here, to: here, start: now, seconds: 1,
                          headingFrom: heading, headingTo: heading, headingStart: now, lastFix: now)
            if following { startFlight() }
            return
        }
        // About one fix a second: glide over as long as the last gap took, so it never stands still.
        let gap = glide.lastFix.map { now.timeIntervalSince($0) } ?? 1
        glide.lastFix = now
        glide.from = marker.coordinate
        glide.to = here
        glide.start = now
        glide.seconds = min(max(gap, 0.3), 1.5)
        if let course {
            glide.headingFrom = marker.heading
            glide.headingTo = course
            glide.headingStart = now
            glide.headingSeconds = glide.seconds
            glide.headingEven = true
        }
    }

    /// Standing still, the compass turns your arrow and the map; running, the direction you run does.
    private func compassTurned() {
        guard let compass = you.compass, !moving, let marker else { return }
        glide.headingFrom = marker.heading
        glide.headingTo = compass
        glide.headingStart = .now
        glide.headingSeconds = 0.5
        glide.headingEven = false
    }

    /// One frame: move the arrow a little, and the map with it while following.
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

        guard following else { return }
        var camera = camera(for: next)
        if let flight {
            let k = now.timeIntervalSince(flight.start) / Self.flightSeconds
            if k < 1 {
                camera = Self.blend(flight.from, camera, 1 - (1 - k) * (1 - k))
            } else {
                self.flight = nil
            }
        }
        setDistance = camera.distance
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { position = .camera(camera) }
    }

    /// Following: from above, turned to where you go, with you a little below the middle.
    private func camera(for m: Marker) -> MapCamera {
        let center = Self.ahead(of: m.coordinate, heading: m.heading, metres: distance * 0.1)
        return MapCamera(centerCoordinate: center, distance: distance, heading: m.heading, pitch: 0)
    }

    /// Part of the way from one camera to another: the zoom changes evenly, the heading turns the short way.
    private static func blend(_ a: MapCamera, _ b: MapCamera, _ k: Double) -> MapCamera {
        let distance = exp(log(max(a.distance, 1)) + (log(max(b.distance, 1)) - log(max(a.distance, 1))) * k)
        return MapCamera(
            centerCoordinate: CLLocationCoordinate2D(
                latitude: a.centerCoordinate.latitude + (b.centerCoordinate.latitude - a.centerCoordinate.latitude) * k,
                longitude: a.centerCoordinate.longitude + (b.centerCoordinate.longitude - a.centerCoordinate.longitude) * k),
            distance: distance,
            heading: turn(a.heading, toward: b.heading, by: k),
            pitch: 0)
    }

    /// Part of the way from one heading to another, the short way round.
    private static func turn(_ a: Double, toward b: Double, by k: Double) -> Double {
        let diff = (b - a + 540).truncatingRemainder(dividingBy: 360) - 180
        return (a + diff * k + 360).truncatingRemainder(dividingBy: 360)
    }

    /// The point some metres away in a direction. Fine for the short distances on a run.
    static func ahead(of c: CLLocationCoordinate2D, heading: Double, metres: Double) -> CLLocationCoordinate2D {
        let rad = heading * .pi / 180
        return CLLocationCoordinate2D(latitude: c.latitude + cos(rad) * metres / 111_320,
                                      longitude: c.longitude + sin(rad) * metres / (111_320 * cos(c.latitude * .pi / 180)))
    }

    /// The route with some room around it.
    static func rect(_ coords: [CLLocationCoordinate2D]) -> MKMapRect {
        let points = coords.map(MKMapPoint.init)
        guard let first = points.first else { return .world }
        var r = MKMapRect(origin: first, size: MKMapSize(width: 0, height: 0))
        for p in points.dropFirst() { r = r.union(MKMapRect(origin: p, size: MKMapSize(width: 0, height: 0))) }
        let pad = max(r.size.width, r.size.height) * 0.12 + 100
        return r.insetBy(dx: -pad, dy: -pad)
    }
}
