import CoreLocation
import MapKit
import SwiftUI

/// The route on a map, with you on it. While it follows you it looks ahead at a slant, like 3D on the
/// iPhone, turned to where you run; the whole route is flat from above. Turn the crown to zoom, also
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

    var body: some View {
        NavigationStack {
            if let route = receiver.route {
                // No title: the workout's name sits on the map. The time stays, the Watch always shows it.
                map(route)
                    .toolbar {
                        // Another coming workout's route, when the next one is not the one you want.
                        if receiver.routes.count > 1 {
                            ToolbarItem(placement: .topBarLeading) {
                                Button { showList = true } label: {
                                    Image(systemName: "list.bullet")
                                }
                                .accessibilityLabel(Text("Andere training"))
                            }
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
        .onMapCameraChange(frequency: .continuous) { context in mapHeading = context.camera.heading }
        .onMapCameraChange(frequency: .onEnd) { context in
            guard position.positionedByUser, following else { return }
            // The crown only zooms: keep following at the new distance. A drag away from you stops it.
            let center = CLLocation(latitude: context.camera.centerCoordinate.latitude,
                                    longitude: context.camera.centerCoordinate.longitude)
            if let here = you.location {
                let expected = Self.ahead(of: here.coordinate, heading: heading, metres: lookAhead)
                if center.distance(from: CLLocation(latitude: expected.latitude, longitude: expected.longitude))
                    < max(60, distance * 0.2) {
                    distance = context.camera.distance
                    moveToYou(animated: false)
                    return
                }
            }
            following = false
        }
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    following = false
                    withAnimation { position = .rect(Self.rect(route.coordinates)) }
                } label: {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                }
                .accessibilityLabel(Text("Hele route"))
                Spacer()
                // Which workout this is, small between the buttons, clear of your arrow.
                Text(verbatim: route.workout)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.6), in: Capsule())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                // Like re-centring in Apple Maps: only there once you look around on your own.
                if !following {
                    Button {
                        follow(route)
                    } label: {
                        Image(systemName: "location")
                    }
                    .accessibilityLabel(Text("Volg mij"))
                } else {
                    // Holds the button's place, so the name stays in the middle.
                    Color.clear
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// Follows you, turned to where you run. Until your location is known, it shows the whole route.
    private func follow(_ route: RouteReceiver.Route) {
        following = true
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
        let center = Self.ahead(of: here.coordinate, heading: heading, metres: lookAhead)
        let camera = MapCamera(centerCoordinate: center, distance: distance, heading: heading, pitch: Self.tilt)
        if animated {
            withAnimation(.linear(duration: 0.8)) { position = .camera(camera) }
        } else {
            position = .camera(camera)
        }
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
