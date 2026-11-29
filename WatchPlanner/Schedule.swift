import Foundation
import Observation

// An event (usually a race) with its training schedule, stored as JSON.

struct TrainingSchedule: Codable, Equatable {
    var name: String
    var defaultTime: String
    var workouts: [PlannedWorkout]
    /// Race day as "yyyy-MM-dd", optional.
    var raceDate: String? = nil
    /// How long the event itself is, in km, when you set it. See eventKm for a guess when you did not.
    var km: Double? = nil
}

extension TrainingSchedule {
    /// How long the event is: as you set it, or else from the race-day workout, a distance in the name
    /// ("Trailrun 15 km", "10k"), or a half or whole marathon.
    var eventKm: Double? {
        if let km, km > 0 { return km }
        if let raceDate, let race = workouts.first(where: { $0.date == raceDate }), let km = race.distanceKm {
            return km
        }
        let l = name.lowercased().replacingOccurrences(of: ",", with: ".")
        if let re = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*k(?:m|ilomet)?\b"#),
           let m = re.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)),
           let r = Range(m.range(at: 1), in: l), let km = Double(l[r]), km > 0 {
            return km
        }
        if l.contains("halve") || l.contains("half") { return 21.1 }
        if l.contains("marathon") { return 42.2 }
        return nil
    }
}

extension PlannedWorkout {
    /// All the distance in the workout together, or nil when no part has a distance.
    var distanceKm: Double? {
        var total = 0.0
        for step in [warmup, cooldown].compactMap({ $0 }) where step.goal.type == .distance {
            total += step.goal.value ?? 0
        }
        for block in blocks ?? [] {
            for step in block.steps where step.goal.type == .distance {
                total += (step.goal.value ?? 0) * Double(block.iterations)
            }
        }
        return total > 0 ? total : nil
    }
}

struct PlannedWorkout: Codable, Equatable, Identifiable {
    var date: String
    var name: String
    var warmup: StepSpec?
    var blocks: [BlockSpec]?
    var cooldown: StepSpec?
    /// What you are going to do and why, in plain words, from your AI or yourself.
    var note: String? = nil
    /// File name of a GPX route kept by the app (see RouteFiles), optional.
    var route: String? = nil

    var id: String { "\(date) \(name)" }
}

struct BlockSpec: Codable, Equatable {
    var iterations: Int
    var steps: [IntervalSpec]
}

struct IntervalSpec: Codable, Equatable {
    var purpose: Purpose
    var goal: GoalSpec
    var zone: Int?

    enum Purpose: String, Codable { case work, recovery }
}

struct StepSpec: Codable, Equatable {
    var goal: GoalSpec
    var zone: Int?
}

struct GoalSpec: Codable, Equatable {
    var type: GoalType
    var value: Double?
    var unit: String?

    enum GoalType: String, Codable { case time, distance, open }
}

// MARK: - Dates

enum ScheduleDates {
    static let calendar = Calendar.current

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func day(_ string: String) -> Date? {
        dayFormatter.date(from: string)
    }

    /// The day of a moment, as "yyyy-MM-dd".
    static func string(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    /// "07:00" -> (7, 0)
    static func time(_ string: String) -> (hour: Int, minute: Int)? {
        let parts = string.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return (parts[0], parts[1])
    }

    /// Date plus default time, as the components WorkoutScheduler wants.
    static func components(day: String, time: String) -> DateComponents? {
        guard let date = self.day(day), let t = self.time(time) else { return nil }
        var c = calendar.dateComponents([.year, .month, .day], from: date)
        c.hour = t.hour
        c.minute = t.minute
        return c
    }

    /// The Watch shows a scheduled workout in the Workout app on its own day.
    /// Returns that day while it is still ahead, or nil when it is today.
    static func watchVisibleFrom(_ day: String, now: Date = .now) -> Date? {
        guard let date = self.day(day), date > calendar.startOfDay(for: now) else { return nil }
        return date
    }

    static func isPast(_ day: String, now: Date = .now) -> Bool {
        guard let date = self.day(day) else { return true }
        return date < calendar.startOfDay(for: now)
    }
}

// MARK: - Validation

struct ScheduleError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

extension TrainingSchedule {
    /// Decodes and checks a schedule. Throws a ScheduleError with a message in the app language.
    static func decode(_ data: Data) throws -> TrainingSchedule {
        let schedule: TrainingSchedule
        do {
            schedule = try JSONDecoder().decode(TrainingSchedule.self, from: data)
        } catch let DecodingError.keyNotFound(key, ctx) {
            throw ScheduleError(message: String(localized: "Veld \"\(key.stringValue)\" ontbreekt\(path(ctx))."))
        } catch let DecodingError.dataCorrupted(ctx) {
            throw ScheduleError(message: String(localized: "Geen geldige JSON\(path(ctx))."))
        } catch let DecodingError.typeMismatch(_, ctx) {
            throw ScheduleError(message: String(localized: "Verkeerd type\(path(ctx))."))
        } catch let DecodingError.valueNotFound(_, ctx) {
            throw ScheduleError(message: String(localized: "Waarde ontbreekt\(path(ctx))."))
        } catch {
            throw ScheduleError(message: String(localized: "Geen geldige JSON."))
        }
        guard !schedule.workouts.isEmpty else {
            throw ScheduleError(message: String(localized: "Er staan geen trainingen in het schema."))
        }
        try schedule.validate()
        return schedule
    }

    private static func path(_ ctx: DecodingError.Context) -> String {
        let p = ctx.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
        return p.isEmpty ? "" : String(localized: " bij \(p)", comment: "Where in the JSON an error is, like \" bij workouts.2.name\"")
    }

    func validate() throws {
        guard ScheduleDates.time(defaultTime) != nil else {
            throw ScheduleError(message: String(localized: "defaultTime moet zoiets zijn als \"07:00\"."))
        }
        if let raceDate, ScheduleDates.day(raceDate) == nil {
            throw ScheduleError(message: String(localized: "raceDate moet yyyy-mm-dd zijn."))
        }
        for w in workouts {
            let label = "\"\(w.name)\""
            guard ScheduleDates.day(w.date) != nil else {
                throw ScheduleError(message: String(localized: "\(label): datum moet yyyy-mm-dd zijn."))
            }
            let blocks = w.blocks ?? []
            if blocks.isEmpty {
                throw ScheduleError(message: String(localized: "\(label): voeg minstens een block toe."))
            }
            try w.warmup.map { try $0.validate(label) }
            try w.cooldown.map { try $0.validate(label) }
            for b in blocks {
                guard b.iterations >= 1 else {
                    throw ScheduleError(message: String(localized: "\(label): iterations moet minstens 1 zijn."))
                }
                guard !b.steps.isEmpty else {
                    throw ScheduleError(message: String(localized: "\(label): een block heeft geen stappen."))
                }
                for s in b.steps {
                    try s.goal.validate(label)
                    try validateZone(s.zone, label)
                }
            }
        }
    }
}

private func validateZone(_ zone: Int?, _ label: String) throws {
    if let zone, !(1...5).contains(zone) {
        throw ScheduleError(message: String(localized: "\(label): zone moet tussen 1 en 5 liggen."))
    }
}

extension StepSpec {
    func validate(_ label: String) throws {
        try goal.validate(label)
        try validateZone(zone, label)
    }
}

extension GoalSpec {
    func validate(_ label: String) throws {
        switch type {
        case .open:
            return
        case .time:
            guard unit == "sec" || unit == "min" else {
                throw ScheduleError(message: String(localized: "\(label): tijd heeft unit \"sec\" of \"min\" nodig."))
            }
        case .distance:
            guard unit == "km" else {
                throw ScheduleError(message: String(localized: "\(label): afstand heeft unit \"km\" nodig."))
            }
        }
        guard let value, value > 0 else {
            throw ScheduleError(message: String(localized: "\(label): een doel heeft een waarde groter dan 0 nodig."))
        }
    }

    /// Short label, like "3 min" or "12 km". The same in both languages, and the parser reads it.
    var label: String {
        switch type {
        case .open: return "open"
        case .distance where (value ?? 0) < 1:
            return "\(Int(((value ?? 0) * 1000).rounded())) m"
        default:
            let v = value ?? 0
            let number = v == v.rounded() ? String(Int(v)) : String(v)
            return "\(number) \(unit ?? "")"
        }
    }
}

// MARK: - Store

// All events, saved as events.json in Documents. A new install starts empty;
// an older pasted schedule.json from before goals existed becomes the first event.

@MainActor
@Observable
final class ScheduleStore {
    private(set) var events: [TrainingSchedule] = []
    private(set) var loadError: String?

    private var eventsURL: URL { URL.documentsDirectory.appending(path: "events.json") }
    private var oldScheduleURL: URL { URL.documentsDirectory.appending(path: "schedule.json") }

    init() { load() }

    func load() {
        do {
            if FileManager.default.fileExists(atPath: eventsURL.path()) {
                events = try JSONDecoder().decode([TrainingSchedule].self, from: Data(contentsOf: eventsURL))
            } else if FileManager.default.fileExists(atPath: oldScheduleURL.path()) {
                events = [try TrainingSchedule.decode(Data(contentsOf: oldScheduleURL))]
            }
            loadError = nil
        } catch {
            loadError = String(localized: "Opgeslagen doelen konden niet geladen worden. \(error.localizedDescription)")
        }
    }

    func event(named name: String) -> TrainingSchedule? {
        events.first { $0.name == name }
    }

    /// Adds an event, or replaces the one with the same name.
    func upsert(_ event: TrainingSchedule) throws {
        var all = events
        if let i = all.firstIndex(where: { $0.name == event.name }) {
            // A workout that is edited or pasted again keeps its GPX route.
            var event = event
            let routes = Dictionary(all[i].workouts.compactMap { w in w.route.map { (w.id, $0) } }) { a, _ in a }
            for j in event.workouts.indices where event.workouts[j].route == nil {
                event.workouts[j].route = routes[event.workouts[j].id]
            }
            all[i] = event
        } else {
            all.append(event)
        }
        try save(all)
    }

    /// Saves changes to an event, also when its name changed.
    func update(_ oldName: String, to event: TrainingSchedule) throws {
        let name = event.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw ScheduleError(message: String(localized: "Geef je doel een naam.")) }
        guard name == oldName || self.event(named: name) == nil else {
            throw ScheduleError(message: String(localized: "Er is al een doel met die naam."))
        }
        var all = events
        guard let i = all.firstIndex(where: { $0.name == oldName }) else { return }
        all[i] = event
        all[i].name = name
        try save(all)
    }

    func deleteEvent(named name: String) throws {
        try save(events.filter { $0.name != name })
    }

    func add(_ workout: PlannedWorkout, to eventName: String) throws {
        guard var e = event(named: eventName) else { return }
        guard !e.workouts.contains(where: { $0.id == workout.id }) else {
            throw ScheduleError(message: String(localized: "Er staat al een training met deze naam op die dag."))
        }
        e.workouts.append(workout)
        e.workouts.sort { $0.date < $1.date }
        try upsert(e)
    }

    func replace(_ old: PlannedWorkout, with new: PlannedWorkout, in eventName: String) throws {
        guard var e = event(named: eventName) else { return }
        guard !e.workouts.contains(where: { $0.id == new.id && $0.id != old.id }) else {
            throw ScheduleError(message: String(localized: "Er staat al een training met deze naam op die dag."))
        }
        e.workouts.removeAll { $0.id == old.id }
        e.workouts.append(new)
        e.workouts.sort { $0.date < $1.date }
        try upsert(e)
    }

    /// Sets or clears a workout's GPX route. The old route file goes away.
    func setRoute(_ route: String?, for workoutID: String, in eventName: String) throws {
        var all = events
        guard let i = all.firstIndex(where: { $0.name == eventName }),
              let j = all[i].workouts.firstIndex(where: { $0.id == workoutID }) else { return }
        let old = all[i].workouts[j].route
        all[i].workouts[j].route = route
        try save(all)
        if let old, old != route { RouteFiles.remove(old) }
    }

    func delete(_ workout: PlannedWorkout, from eventName: String) throws {
        guard var e = event(named: eventName) else { return }
        e.workouts.removeAll { $0.id == workout.id }
        try upsert(e)
    }

    private func save(_ all: [TrainingSchedule]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        try encoder.encode(all).write(to: eventsURL, options: .atomic)
        events = all
        loadError = nil
    }
}
