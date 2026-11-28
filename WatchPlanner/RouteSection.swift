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

    /// What the full map does: follow you, follow you and turn with you, or stay where you put it.
    enum Mode { case follow, followTurning, free }

    @State private var mode: Mode = .follow
    @State private var position: MapCameraPosition = .automatic
    /// Metres from the camera to you while following. Close, so the route is big while running.
    @State private var distance: Double = 450
    @State private var you = LocationFollower()

    private var wholeRoute: MapCameraPosition { .rect(Self.rect(route.points.map(\.coordinate))) }
    private var following: Bool { mode != .free }

    var body: some View {
        let coords = route.points.map(\.coordinate)
        Map(position: $position,
            // While following you can pinch to zoom; to look around, tap the route button.
            interactionModes: !interactive ? [] : following ? [.zoom] : .all) {
            MapPolyline(coordinates: coords)
                .stroke(.black.opacity(0.5), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: coords)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            if let start = coords.first {
                Annotation("Start", coordinate: start) {
                    // White, so it does not look like your own lime location dot.
                    Circle()
                        .fill(.white)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(.black, lineWidth: 3))
                }
            }
            // Where you are now, once you allowed it. Shown only, never stored.
            UserAnnotation()
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .mapControls {
            if interactive {
                MapCompass()
                MapScaleView()
            }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            // Keep the zoom you pinched to; ignore the moves Rondje makes itself.
            if following, position.positionedByUser { distance = context.camera.distance }
        }
        .onAppear {
            position = wholeRoute
            if interactive { you.start() }
        }
        .onDisappear { you.stop() }
        .onChange(of: you.location) { move() }
        .onChange(of: you.heading) { if mode == .followTurning { move() } }
        .overlay(alignment: .bottomTrailing) {
            if interactive { buttons }
        }
    }

    /// Puts you in the middle, at the chosen zoom, north up or turned to where you go.
    private func move(animated: Bool = false) {
        guard following, let here = you.location else { return }
        let camera = MapCamera(centerCoordinate: here.coordinate, distance: distance,
                               heading: mode == .followTurning ? (you.heading ?? 0) : 0, pitch: 0)
        if animated {
            withAnimation { position = .camera(camera) }
        } else {
            position = .camera(camera)
        }
    }

    // Big and within thumb reach while running.
    private var buttons: some View {
        VStack(spacing: 12) {
            mapButton("Hele route", "point.topleft.down.to.point.bottomright.curvepath", active: mode == .free) {
                mode = .free
                withAnimation { position = wholeRoute }
            }
            // Like Apple Maps: tap to follow you, tap again to turn the map with you.
            mapButton(mode == .followTurning ? "Volg mij, draait mee" : "Volg mij",
                      mode == .followTurning ? "location.north.line.fill" : "location.fill",
                      active: following) {
                if distance > 1500 { distance = 450 }
                mode = mode == .follow ? .followTurning : .follow
                move(animated: true)
            }
        }
        .padding(.trailing, 16)
        .padding(.bottom, 40)
    }

    private func mapButton(_ title: LocalizedStringKey, _ icon: String, active: Bool,
                           action: @escaping () -> Void) -> some View {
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

/// Your position and direction while the full map is open. Shown only, never stored.
/// While you run, the direction is where you are going, so it also works with the phone in a pocket.
/// Standing still, it is where the phone points.
@MainActor
@Observable
final class LocationFollower: NSObject, CLLocationManagerDelegate {
    private(set) var location: CLLocation?
    private(set) var heading: Double?

    private let manager = CLLocationManager()
    private var compass: Double?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .fitness
        manager.headingFilter = 5
    }

    func start() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in
            self.location = last
            // Faster than walking: use the direction you move in.
            if last.speed > 1.5, last.course >= 0 { self.heading = last.course } else if let c = self.compass { self.heading = c }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            self.compass = value
            if (self.location?.speed ?? 0) <= 1.5 { self.heading = value }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
                manager.startUpdatingLocation()
                manager.startUpdatingHeading()
            }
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
