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

    /// What the full map does: follow you, follow you and turn with you, show the whole route,
    /// or stay where you swiped or zoomed it to.
    enum Mode { case follow, followTurning, whole, free }

    @State private var mode: Mode = .follow
    @State private var position: MapCameraPosition = .automatic
    /// Metres from the camera to you while following. Close, so the route is big while running.
    private let distance: Double = 450
    @State private var you = LocationFollower()

    private var wholeRoute: MapCameraPosition { .rect(Self.rect(route.points.map(\.coordinate))) }
    private var following: Bool { mode == .follow || mode == .followTurning }
    /// When the camera last moved to you, to glide over the same time the next fix takes.
    @State private var lastMove: Date?
    /// The camera Rondje last put on screen, and the glide that is moving it.
    @State private var shown: MapCamera?
    @State private var gliding: Task<Void, Never>?

    var body: some View {
        let coords = route.points.map(\.coordinate)
        Map(position: $position,
            interactionModes: interactive ? .all : []) {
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
        .onMapCameraChange(frequency: .onEnd) {
            // Like Google Maps: any swipe or zoom of your own stops following,
            // until you tap Volg mij. The moves Rondje makes itself do not count.
            if position.positionedByUser {
                gliding?.cancel()
                shown = nil
                mode = .free
            }
        }
        .onAppear {
            position = wholeRoute
            if interactive { you.start() }
        }
        .onDisappear {
            gliding?.cancel()
            you.stop()
        }
        .onChange(of: you.revision) {
            // A new position glides, and turns along in the same move; a compass turn alone turns.
            if you.lastWasPosition { move(.glide) } else if mode == .followTurning { move(.turn) }
        }
        .overlay(alignment: .bottomTrailing) {
            if interactive { buttons }
        }
    }

    enum Motion { case glide, turn, jump }

    /// Puts you in the middle, at the chosen zoom, north up or turned to where you go.
    private func move(_ motion: Motion) {
        // Not while your fingers are on the map.
        guard following, !position.positionedByUser, let here = you.location else { return }
        let target = MapCamera(centerCoordinate: here.coordinate, distance: distance,
                               heading: mode == .followTurning ? (you.heading ?? 0) : 0, pitch: 0)
        switch motion {
        case .glide:
            // About one fix per second: glide over as long as the last one took, so it never stops.
            let gap = lastMove.map { Date.now.timeIntervalSince($0) } ?? 1
            lastMove = .now
            glide(to: target, over: min(max(gap, 0.3), 1.5), easing: false)
        case .turn:
            glide(to: target, over: 0.5, easing: true)
        case .jump:
            // From far away (the whole route), let MapKit fly there.
            gliding?.cancel()
            lastMove = .now
            shown = target
            withAnimation(.smooth(duration: 0.6)) { position = .camera(target) }
        }
    }

    /// MapKit runs its own short animation whatever duration you ask, which makes the map
    /// jump once a second. So the camera moves here in small steps, every frame.
    private func glide(to target: MapCamera, over seconds: Double, easing: Bool) {
        gliding?.cancel()
        guard let from = shown else {
            shown = target
            position = .camera(target)
            return
        }
        gliding = Task { @MainActor in
            let start = Date.now
            while !Task.isCancelled {
                if position.positionedByUser { return } // your fingers win
                let t = min(1, Date.now.timeIntervalSince(start) / seconds)
                let k = easing ? 1 - (1 - t) * (1 - t) : t
                let camera = Self.blend(from, target, k)
                shown = camera
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) { position = .camera(camera) }
                if t >= 1 { return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    /// Part of the way from one camera to another, turning the short way round.
    private static func blend(_ a: MapCamera, _ b: MapCamera, _ k: Double) -> MapCamera {
        let turn = (b.heading - a.heading + 540).truncatingRemainder(dividingBy: 360) - 180
        return MapCamera(
            centerCoordinate: CLLocationCoordinate2D(
                latitude: a.centerCoordinate.latitude + (b.centerCoordinate.latitude - a.centerCoordinate.latitude) * k,
                longitude: a.centerCoordinate.longitude + (b.centerCoordinate.longitude - a.centerCoordinate.longitude) * k),
            distance: a.distance + (b.distance - a.distance) * k,
            heading: (a.heading + turn * k + 360).truncatingRemainder(dividingBy: 360),
            pitch: 0)
    }

    // Big and within thumb reach while running.
    private var buttons: some View {
        VStack(spacing: 12) {
            mapButton("Hele route", "point.topleft.down.to.point.bottomright.curvepath", active: mode == .whole) {
                gliding?.cancel()
                shown = nil
                mode = .whole
                withAnimation { position = wholeRoute }
            }
            // Like Apple Maps: tap to follow you, tap again to turn the map with you.
            mapButton(mode == .followTurning ? "Volg mij, draait mee" : "Volg mij",
                      mode == .followTurning ? "location.north.line.fill" : "location.fill",
                      active: following) {
                mode = mode == .follow ? .followTurning : .follow
                position = .automatic // take the map back from your last gesture
                move(.jump)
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
    /// Smoothed, in degrees, so the map turns calmly instead of twitching.
    private(set) var heading: Double?
    /// Goes up with every change, so the map moves once per change.
    private(set) var revision = 0
    private(set) var lastWasPosition = false

    private let manager = CLLocationManager()
    private var compass: Double?

    /// Moves the heading part of the way to the new direction, along the short way round.
    /// Small wobbles are ignored.
    private func steer(to target: Double, share: Double) -> Bool {
        guard let current = heading else { heading = target; return true }
        let diff = (target - current + 540).truncatingRemainder(dividingBy: 360) - 180
        guard abs(diff) >= 3 else { return false }
        heading = (current + diff * share + 360).truncatingRemainder(dividingBy: 360)
        return true
    }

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
            if last.speed > 1.5, last.course >= 0 {
                _ = self.steer(to: last.course, share: 0.6)
            } else if let c = self.compass {
                _ = self.steer(to: c, share: 0.5)
            }
            self.lastWasPosition = true
            self.revision += 1
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            self.compass = value
            if (self.location?.speed ?? 0) <= 1.5, self.steer(to: value, share: 0.35) {
                self.lastWasPosition = false
                self.revision += 1
            }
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
