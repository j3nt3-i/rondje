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
                                LocationPermission.askOnce()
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

    /// The full map follows you; the small one shows the whole route.
    @State private var position: MapCameraPosition?

    private var wholeRoute: MapCameraPosition { .rect(Self.rect(route.points.map(\.coordinate))) }
    private var followMe: MapCameraPosition { .userLocation(followsHeading: false, fallback: wholeRoute) }

    var body: some View {
        let coords = route.points.map(\.coordinate)
        Map(position: Binding(get: { position ?? (interactive ? followMe : wholeRoute) }, set: { position = $0 }),
            interactionModes: interactive ? .all : []) {
            MapPolyline(coordinates: coords)
                .stroke(.black.opacity(0.5), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: coords)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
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
        .overlay(alignment: .bottomTrailing) {
            if interactive {
                // Big and within thumb reach while running. Pan away and following stops;
                // these bring you back.
                VStack(spacing: 12) {
                    mapButton("Hele route", "point.topleft.down.to.point.bottomright.curvepath",
                              active: position?.rect != nil) {
                        withAnimation { position = wholeRoute }
                    }
                    mapButton("Volg mij", "location.fill", active: position?.followsUserLocation ?? true) {
                        withAnimation { position = followMe }
                    }
                }
                .padding(.trailing, 16)
                .padding(.bottom, 40)
            }
        }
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

/// Asks for your location the first time you open a route map full screen.
/// The map shows you only; Rondje does not keep or send your location.
@MainActor
enum LocationPermission {
    private static let manager = CLLocationManager()

    static func askOnce() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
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
