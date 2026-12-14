import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// After the big day: how your race went, read from Apple Health, and a look back at the road there.
// Everything is worked out when you look at it. Only your aim time is kept, with the goal.

/// A finish time, read from your own words and written back.
enum FinishTime {
    /// "1:55" (1 hour 55), "1:52:30", "48:30" (48 minutes), "onder de 2 uur", "1u55", "50 min", or nil.
    static func seconds(from text: String) -> Int? {
        let t = text.lowercased()
        if let g = groups(#"(?<!\d)(\d{1,2})[:.](\d{2})[:.](\d{2})(?!\d)"#, in: t) {
            return g[0] * 3600 + g[1] * 60 + g[2]
        }
        // Two numbers: hours and minutes for a long race, minutes and seconds for a short one.
        if let g = groups(#"(?<!\d)(\d{1,3})[:.](\d{2})(?!\d)"#, in: t), g[1] < 60 {
            return g[0] < 6 ? g[0] * 3600 + g[1] * 60 : g[0] * 60 + g[1]
        }
        if let g = groups(#"(?<!\d)(\d{1,2})\s*(?:u|uur|h|hr|hrs|hour|hours)(?![a-z])\s*(?:en\s*|and\s*)?(\d{1,2})?"#, in: t) {
            return g[0] * 3600 + (g.count > 1 ? g[1] : 0) * 60
        }
        if let g = groups(#"(?<!\d)(\d{1,3})\s*(?:min|mins|minuut|minuten|minute|minutes)(?![a-z])"#, in: t) {
            return g[0] * 60
        }
        return nil
    }

    /// "1:52:30" or "48:12".
    static func text(_ seconds: Int) -> String {
        let s = abs(seconds)
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// A gap in words: "48 sec", "2:14 min", "1 u 4 min".
    static func gap(_ seconds: Int) -> String {
        let s = abs(seconds)
        if s < 60 { return String(localized: "\(s) sec", comment: "A short time gap in seconds") }
        if s < 3600 { return String(localized: "\(text(s)) min", comment: "A time gap in minutes and seconds, like 2:14 min") }
        return spoken(s)
    }

    /// "1 u 55 min", to check what Rondje read.
    static func spoken(_ seconds: Int) -> String {
        let h = seconds / 3600, m = seconds / 60 % 60, s = seconds % 60
        if h > 0 { return s > 0 ? String(localized: "\(h) u \(m) min \(s) sec", comment: "Duration") : String(localized: "\(h) u \(m) min", comment: "Duration in hours and minutes") }
        return s > 0 ? String(localized: "\(m) min \(s) sec", comment: "Duration") : String(localized: "\(m) min", comment: "Duration in minutes")
    }

    private static func groups(_ pattern: String, in text: String) -> [Int]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<m.numberOfRanges).compactMap { i in
            Range(m.range(at: i), in: text).flatMap { Int(text[$0]) }
        }
    }
}

/// One week on the road to the big day.
struct RoadWeek: Equatable {
    var start: Date
    /// Trainings planned this week, and how many of them Apple Health saw you do.
    var planned: Int
    var done: Int
    var km: Double
    /// The longest run of this week.
    var longestKm: Double?
}

/// Your goal once the big day is behind you.
struct GoalFinish: Equatable, Identifiable {
    var name: String
    var style: GoalStyle
    var raceDay: String
    /// Your race from Apple Health, or nil when it shows none.
    var run: DoneRun?
    var aim: Int?
    /// Trainings planned before the big day, and how many of them Apple Health saw you do.
    var planned: Int
    var done: Int
    var km: Double
    var minutes: Double
    var longestKm: Double?
    var weeks: Int
    /// Week by week, from your first training to the big day.
    var road: [RoadWeek] = []

    var id: String { "\(name) \(raceDay)" }

    var seconds: Int? { run.map { Int(($0.minutes * 60).rounded()) } }

    /// Your time minus your aim: below zero is faster.
    var gap: Int? {
        guard let seconds, let aim else { return nil }
        return seconds - aim
    }

    /// Only when the big day is behind you, or it is today and Apple Health has your race.
    static func make(_ event: TrainingSchedule, done: [String: DoneRun], race: DoneRun?, now: Date = .now) -> GoalFinish? {
        guard !event.isTrial, let raceDay = event.raceDate, let day = ScheduleDates.day(raceDay) else { return nil }
        let today = ScheduleDates.calendar.startOfDay(for: now)
        guard day < today || (day == today && race != nil) else { return nil }
        let before = event.workouts.filter { $0.date < raceDay }
        let runs = before.compactMap { done[$0.id] }
        let first = before.compactMap { ScheduleDates.day($0.date) }.min() ?? day
        let days = ScheduleDates.calendar.dateComponents([.day], from: first, to: day).day ?? 0

        // Every week from the first training on, also the ones without a run.
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = .current
        func weekStart(_ d: Date) -> Date { cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d }
        var road: [RoadWeek] = []
        var week = weekStart(first)
        while week <= weekStart(day), road.count < 60, let next = cal.date(byAdding: .weekOfYear, value: 1, to: week) {
            let inWeek = before.filter { w in ScheduleDates.day(w.date).map { $0 >= week && $0 < next } ?? false }
            let ran = inWeek.compactMap { done[$0.id] }
            road.append(RoadWeek(start: week, planned: inWeek.count, done: ran.count,
                                 km: ran.compactMap(\.km).reduce(0, +), longestKm: ran.compactMap(\.km).max()))
            week = next
        }
        // The week of the race only counts when you trained in it.
        if road.count > 1, road.last?.planned == 0 { road.removeLast() }

        return GoalFinish(
            name: event.name, style: GoalStyle(event), raceDay: raceDay, run: race, aim: event.aimSeconds,
            planned: before.count, done: runs.count,
            km: runs.compactMap(\.km).reduce(0, +), minutes: runs.map(\.minutes).reduce(0, +),
            longestKm: runs.compactMap(\.km).max().flatMap { $0 > 0.05 ? $0 : nil },
            weeks: max(1, Int((Double(days) / 7).rounded(.up))),
            road: road
        )
    }

    /// The facts for Apple Intelligence, in English so the model reads them best.
    var facts: String {
        var lines = ["Goal: \(name)" + (style == .trail ? " (a trail run)" : "")]
        if let seconds, let run {
            var line = "Finish time: \(FinishTime.text(seconds))"
            if let km = run.km, km > 0.05 { line += ", \(String(format: "%.1f", km)) km" }
            if let pace = run.pace { line += ", pace \(pace)" }
            lines.append(line)
        }
        if let aim, let gap {
            let how = abs(gap) < 5 ? "exactly the aim" : gap < 0 ? "\(FinishTime.text(-gap)) faster than the aim" : "\(FinishTime.text(gap)) slower than the aim"
            lines.append("Aim time: \(FinishTime.text(aim)), so \(how)")
        }
        if done > 0 {
            lines.append("Training: \(done) of \(planned) planned runs done in \(weeks) weeks, \(Int(km.rounded())) km in total")
            if let longestKm { lines.append("Longest training run: \(String(format: "%.1f", longestKm)) km") }
        } else {
            lines.append("Training: \(planned) runs planned in \(weeks) weeks")
        }
        return lines.joined(separator: "\n")
    }

    /// The story without Apple Intelligence.
    var plainStory: String {
        var parts: [String] = []
        if let seconds {
            parts.append(String(localized: "Je liep \(name) in \(FinishTime.text(seconds)).", comment: "Finish story: goal name, finish time"))
        } else {
            parts.append(String(localized: "Je hebt \(name) gelopen.", comment: "Finish story: goal name"))
        }
        if let gap {
            if abs(gap) < 5 {
                parts.append(String(localized: "Precies je doeltijd, op de seconde.", comment: "Finish story"))
            } else if gap < 0 {
                parts.append(String(localized: "Dat is \(FinishTime.gap(gap)) sneller dan je doel.", comment: "Finish story: the time gap"))
            } else {
                parts.append(String(localized: "Dat is \(FinishTime.gap(gap)) boven je doel, en toch gefinisht.", comment: "Finish story: the time gap"))
            }
        }
        if done > 0 {
            parts.append(String(localized: "In \(weeks) weken deed je \(done) trainingen, samen \(DoneRun.kmText(km)).", comment: "Finish story: weeks, trainings, distance"))
        }
        parts.append(String(localized: "Al die rondjes hebben zich uitbetaald.", comment: "Finish story, last line"))
        return parts.joined(separator: " ")
    }

    #if DEBUG
    /// Made-up numbers, to look at the finish in a test build.
    static func sample(_ event: TrainingSchedule) -> GoalFinish {
        let km: [Double] = [14.2, 18.5, 22.1, 26.4, 30.8, 24.3, 34.6, 38.9, 27.5, 15.8]
        let done = [3, 3, 4, 3, 4, 3, 4, 4, 3, 3]
        let longest: [Double] = [6.1, 8.2, 10.4, 12.0, 14.5, 11.2, 16.3, 18.3, 12.1, 8.0]
        let raceDay = event.raceDate.flatMap(ScheduleDates.day) ?? .now
        let road = km.indices.map { i in
            RoadWeek(start: ScheduleDates.calendar.date(byAdding: .day, value: -7 * (km.count - i), to: raceDay) ?? raceDay,
                     planned: 4, done: done[i], km: km[i], longestKm: longest[i])
        }
        return GoalFinish(name: event.name, style: GoalStyle(event), raceDay: event.raceDate ?? ScheduleDates.string(.now),
                          run: DoneRun(start: .now, minutes: 112.5, km: 21.2, heartRate: 162), aim: event.aimSeconds ?? 115 * 60,
                          planned: 40, done: done.reduce(0, +), km: km.reduce(0, +), minutes: 1_935, longestKm: 18.3,
                          weeks: km.count, road: road)
    }
    #endif
}

extension WorkoutAI {
    /// A few warm sentences about your race, written on your iPhone, or nil without Apple Intelligence.
    static func finishStory(_ finish: GoalFinish) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), isAvailable {
            let language = Format.isEnglish ? "English, addressing the runner as you" : "Dutch, addressing the runner as je"
            let instructions = """
            You are Rondje, a running app. The runner just finished the race they trained for. \
            Write a short, warm story about it in \(language). Informal and upbeat, like a friend cheering them on. \
            Tell it as a little story: the weeks of training, then the big day, then the result. \
            Pick the two or three facts that matter most; do not list them all. \
            Three or four short sentences in one paragraph. Never write about yourself. \
            Use only the facts given. Never invent numbers, places, weather, people or feelings. \
            No dashes, emoji, hashtags or title.
            """
            guard let text = try? await LanguageModelSession(instructions: instructions)
                .respond(to: "Facts:\n\(finish.facts)", options: GenerationOptions(temperature: 0.7)).content
            else { return nil }
            let clean = text
                .replacingOccurrences(of: " \u{2014} ", with: ", ")
                .replacingOccurrences(of: "\u{2014}", with: ", ")
                .replacingOccurrences(of: " \u{2013} ", with: ", ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? nil : clean
        }
        #endif
        return nil
    }
}
