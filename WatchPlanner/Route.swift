import CoreLocation
import Foundation

// A route from a GPX file, for a workout: the track, its distance and how much you climb.
// The file is copied into the app, so it stays when the original moves or goes away.

struct GPXRoute {
    struct Point {
        var coordinate: CLLocationCoordinate2D
        var elevation: Double?
        /// Kilometres from the start.
        var km: Double
    }

    var name: String?
    var points: [Point]

    var km: Double { points.last?.km ?? 0 }
    /// Metres up and down, ignoring small wiggles in the GPS height.
    var climb: Double { Self.totals(points.compactMap(\.elevation)).up }
    var descent: Double { Self.totals(points.compactMap(\.elevation)).down }
    var hasElevation: Bool { points.contains { $0.elevation != nil } }

    /// At most `count` points with a height, evenly along the route, for the profile chart.
    func profile(count: Int = 200) -> [(km: Double, elevation: Double)] {
        let withHeight = points.compactMap { p in p.elevation.map { (km: p.km, elevation: $0) } }
        guard withHeight.count > count else { return withHeight }
        let step = Double(withHeight.count - 1) / Double(count - 1)
        return (0..<count).map { withHeight[Int((Double($0) * step).rounded())] }
    }

    /// Climb and descent, counted only once the height has moved more than a few metres.
    static func totals(_ heights: [Double], threshold: Double = 4) -> (up: Double, down: Double) {
        guard var anchor = heights.first else { return (0, 0) }
        var up = 0.0, down = 0.0
        for h in heights.dropFirst() {
            let d = h - anchor
            if d >= threshold { up += d; anchor = h } else if d <= -threshold { down -= d; anchor = h }
        }
        return (up, down)
    }

    // MARK: - Reading GPX

    struct ReadError: LocalizedError {
        var errorDescription: String? { String(localized: "Dit lijkt geen GPX-bestand met een route.") }
    }

    /// Reads track points, or route points when there is no track.
    static func read(_ data: Data) throws -> GPXRoute {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        let raw = reader.track.isEmpty ? reader.route : reader.track
        guard raw.count >= 2 else { throw ReadError() }

        var points: [Point] = []
        var km = 0.0
        var last: CLLocation?
        for (c, ele) in raw {
            let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            if let last { km += here.distance(from: last) / 1000 }
            last = here
            points.append(Point(coordinate: c, elevation: ele, km: km))
        }
        let name = reader.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return GPXRoute(name: name?.isEmpty == false ? name : nil, points: points)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var track: [(CLLocationCoordinate2D, Double?)] = []
        var route: [(CLLocationCoordinate2D, Double?)] = []
        var name: String?

        private var point: (CLLocationCoordinate2D, Double?, isTrack: Bool)?
        private var text = ""
        private var depthInPoint = false

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            text = ""
            let tag = element.split(separator: ":").last.map(String.init) ?? element
            guard tag == "trkpt" || tag == "rtept",
                  let lat = attributes["lat"].flatMap(Double.init),
                  let lon = attributes["lon"].flatMap(Double.init),
                  (-90...90).contains(lat), (-180...180).contains(lon) else { return }
            point = (CLLocationCoordinate2D(latitude: lat, longitude: lon), nil, tag == "trkpt")
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            let tag = element.split(separator: ":").last.map(String.init) ?? element
            switch tag {
            case "ele":
                point?.1 = Double(text.trimmingCharacters(in: .whitespacesAndNewlines))
            case "name":
                // The first name outside a point names the route.
                if point == nil, name == nil { name = text }
            case "trkpt", "rtept":
                if let p = point {
                    if p.isTrack { track.append((p.0, p.1)) } else { route.append((p.0, p.1)) }
                }
                point = nil
            default:
                break
            }
            text = ""
        }
    }
}

/// A GPX file kept by the app, for the list of your routes.
struct StoredRoute: Identifiable {
    let file: String
    let route: GPXRoute
    let added: Date
    /// The name you gave it in Rondje, if you did.
    var ownName: String? = nil
    var id: String { file }

    /// Your own name, else the name in the GPX file, else when you added it.
    var title: String {
        ownName ?? route.name ?? String(localized: "Route van \(Format.dayMonth(added))", comment: "A GPX route without a name, by the day it was added, like Route van 26 november")
    }
}

/// GPX files kept by the app, in Documents/Routes: your routes. A workout stores only the file name,
/// so one route can be used for several runs.
enum RouteFiles {
    private static var folder: URL { URL.documentsDirectory.appending(path: "Routes") }

    /// Copies a picked file in, after checking it reads as a route. Returns the stored file name.
    /// The same file picked again is not stored twice.
    static func add(from url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        _ = try GPXRoute.read(data)
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: folder.path())) ?? []
        if let same = existing.first(where: { (try? Data(contentsOf: folder.appending(path: $0))) == data }) {
            return same
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".gpx"
        try data.write(to: folder.appending(path: name), options: .atomic)
        return name
    }

    /// All your routes, the newest first.
    static func all() -> [StoredRoute] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path())) ?? []
        let names = ownNames()
        return files.filter { $0.hasSuffix(".gpx") }.compactMap { stored($0, names: names) }
            .sorted { $0.added > $1.added }
    }

    /// One of your routes, with its name.
    static func stored(_ file: String, names: [String: String]? = nil) -> StoredRoute? {
        guard let route = load(file) else { return nil }
        let url = folder.appending(path: file)
        let added = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        return StoredRoute(file: file, route: route, added: added, ownName: (names ?? ownNames())[file])
    }

    // Your own names for routes, kept beside the GPX files, which stay as they came.
    private static var namesURL: URL { folder.appending(path: "names.json") }

    private static func ownNames() -> [String: String] {
        guard let data = try? Data(contentsOf: namesURL) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    /// Gives a route your own name. Empty goes back to the name in the file.
    static func rename(_ file: String, to name: String) {
        var names = ownNames()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        names[file] = trimmed.isEmpty ? nil : trimmed
        try? JSONEncoder().encode(names).write(to: namesURL, options: .atomic)
        // The Watch shows route names too.
        Task { @MainActor in WatchSync.shared.resend() }
    }

    static func load(_ name: String) -> GPXRoute? {
        guard let data = try? Data(contentsOf: folder.appending(path: name)) else { return nil }
        return try? GPXRoute.read(data)
    }

    static func remove(_ name: String) {
        try? FileManager.default.removeItem(at: folder.appending(path: name))
        rename(name, to: "")
    }
}
