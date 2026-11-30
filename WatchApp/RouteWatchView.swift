import CoreLocation
import MapKit
import SwiftUI

/// The route on a map, with you on it. While it follows you it looks ahead at a slant, like 3D on the
/// iPhone, turned to where you run. Looking around on your own lays it flat, still pointing the same way;
/// the whole route is flat and north up. Turn the crown to zoom, also
/// while it follows you; drag to look around.
struct RouteWatchView: View {
    @Environment(RouteReceiver.self) private var receiver
    @State private var position: MapCameraPosition = .automatic
    @State private var you = WatchLocation()
    @State private var following = true
    /// How far away the camera is while following; the crown changes it.
    @State private var distance: Double = 700
    /// Which way the map points while following: where you run, or where your Watch points while you stand.
    @State private var heading: Double = 0
    /// Which way the map points now, as MapKit reports it, to turn your arrow right.
    @State private var mapHeading: Double = 0
    @State private var showList = false
    /// What the map shows now, as MapKit reports it.
    @State private var lastCamera: MapCamera?
    /// Until then the map is still flying to you, so its zoom is not yet yours.
    @State private var settledAt = Date.distantPast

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
            // You: a white arrow, clear on the lime route, pointing where you run.
            if let here = you.location {
                Annotation("", coordinate: here.coordinate, anchor: .center) {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                        .shadow(color: .black, radius: 0, x: -1, y: -1)
                        .shadow(color: .black, radius: 0, x: 1, y: -1)
                        .shadow(color: .black, radius: 0, x: -1, y: 1)
                        .rotationEffect(.degrees(heading - mapHeading))
                        .accessibilityLabel(Text("Jij"))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .mapControls {}
        // Following without a location: say why, instead of a map that seems to ignore the button.
        .overlay {
            if following && you.location == nil {
                Text(you.denied
                     ? "Rondje mag je locatie niet zien. Zet het aan in Instellingen op je Watch, bij Privacy."
                     : "Je locatie zoeken…")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 8)
            }
        }

        .onAppear { follow(route) }
        .onChange(of: route) { _, new in follow(new) }
        .onChange(of: you.location) {
            if let here = you.location, here.course >= 0, here.speed > 1 { heading = here.course }
            if following { moveToYou(animated: true) }
        }
        // Standing still, the compass turns the map: running, the direction you run decides.
        .onChange(of: you.compass) {
            guard let compass = you.compass, !moving else { return }
            heading = compass
            if following { moveToYou(animated: true) }
        }
        .onMapCameraChange(frequency: .continuous) { context in
            mapHeading = context.camera.heading
            lastCamera = context.camera
        }
        // A drag, however small, is you looking around: stop following, and lay the map flat. It keeps
        // the direction it had, so you do not lose your bearings. Caught here, as MapKit reports no end
        // while it follows you.
        .simultaneousGesture(
            DragGesture(minimumDistance: 4)
                .onChanged { _ in following = false }
                .onEnded { _ in flatten() }
        )
        .toolbar {
            // Only once you look around on your own, like re-centring in Apple Maps. While the map
            // follows you, nothing covers it.
            ToolbarItemGroup(placement: .bottomBar) {
                if !following {
                    Button {
                        withAnimation { position = .rect(Self.rect(route.coordinates)) }
                    } label: {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    }
                    .accessibilityLabel(Text("Hele route"))
                    Spacer()
                    Button {
                        follow(route)
                    } label: {
                        Image(systemName: "location")
                    }
                    .accessibilityLabel(Text("Volg mij"))
                }
            }
        }
    }

    /// Follows you, turned to where you run. Until your location is known, it shows the whole route.
    private func follow(_ route: RouteReceiver.Route) {
        following = true
        settledAt = .now.addingTimeInterval(1.5)
        if you.location == nil {
            withAnimation { position = .rect(Self.rect(route.coordinates)) }
        } else {
            moveToYou(animated: true)
        }
    }

    /// Running or walking fast enough for GPS to know your direction.
    private var moving: Bool {
        guard let here = you.location else { return false }
        return here.course >= 0 && here.speed > 1
    }

    /// Tilt while following, in degrees from straight down.
    private static let tilt: Double = 50
    /// How far ahead of you the middle of the screen is while tilted, so you see what comes.
    private var lookAhead: Double { distance * 0.12 }

    private func moveToYou(animated: Bool) {
        guard let here = you.location else { return }
        // The crown zooms while following: take over the zoom it set, once the fly-in is over.
        if let cam = lastCamera, Date.now > settledAt, abs(cam.distance - distance) / distance > 0.03 {
            distance = min(max(cam.distance, 150), 5000)
        }
        let center = Self.ahead(of: here.coordinate, heading: heading, metres: lookAhead)
        let camera = MapCamera(centerCoordinate: center, distance: distance, heading: heading, pitch: Self.tilt)
        if animated {
            // Short, so the map stands still most of the second between fixes: a drag then takes the
            // map at once, instead of first only stopping a move that is still going.
            withAnimation(.easeOut(duration: 0.3)) { position = .camera(camera) }
        } else {
            position = .camera(camera)
        }
    }

    /// Flat where the map is now, still pointing the same way.
    private func flatten() {
        guard let cam = lastCamera else { return }
        let flat = MapCamera(centerCoordinate: cam.centerCoordinate, distance: cam.distance, heading: cam.heading, pitch: 0)
        withAnimation(.easeInOut(duration: 0.4)) { position = .camera(flat) }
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
