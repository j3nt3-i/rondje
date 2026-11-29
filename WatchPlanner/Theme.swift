import SwiftUI
import UIKit

// Dark look in the style of the Fitness app.

enum Theme {
    static let accent = Color(red: 0.66, green: 1.0, blue: 0.0)   // Fitness lime
    static let card = Color(white: 0.11)
    /// Choices and inputs in the wizard: clearly lighter than the black background.
    static let pill = Color(white: 0.2)
    static let background = Color.black

    static func zone(_ zone: Int?) -> Color {
        switch zone {
        case 1: .blue
        case 2: .cyan
        case 3: .green
        case 4: .orange
        case 5: .red
        default: Color(white: 0.35)
        }
    }
}

// MARK: - Workout kind and icon

enum WorkoutKind {
    case easy, intervals, hills, race

    init(_ w: PlannedWorkout, scheduleName: String?, raceDate: String? = nil) {
        let name = w.name.lowercased()
        let blocks = w.blocks ?? []
        if w.date == raceDate || w.name == scheduleName || name.contains("wedstrijd") {
            self = .race
        } else if name.contains("heuvel") || name.contains("hill") {
            self = .hills
        } else if blocks.count == 1, blocks[0].iterations == 1, blocks[0].steps.count == 1, w.warmup == nil {
            self = .easy
        } else {
            self = .intervals
        }
    }

    var icon: String {
        switch self {
        case .easy: "figure.run"
        case .intervals: "stopwatch.fill"
        case .hills: "mountain.2.fill"
        case .race: "flag.checkered"
        }
    }

    var color: Color {
        switch self {
        case .easy: .cyan
        case .intervals: .orange
        case .hills: .green
        case .race: Theme.accent
        }
    }
}

struct KindIcon: View {
    let kind: WorkoutKind
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: kind.icon)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(kind.color)
            .frame(width: size, height: size)
            .background(kind.color.opacity(0.18), in: Circle())
    }
}

struct ZoneChip: View {
    let zone: Int?

    var body: some View {
        if let zone {
            Text("Z\(zone)")
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(.black)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Theme.zone(zone), in: Capsule())
        }
    }
}

// MARK: - Steps as rows

struct StepLine: Identifiable {
    let id: Int
    let title: String
    let detail: String
    let zone: Int?
    var isRepeat = false
    var indented = false
}

extension PlannedWorkout {
    var stepLines: [StepLine] {
        var lines: [StepLine] = []
        func add(_ title: String, _ goal: GoalSpec?, _ zone: Int?, isRepeat: Bool = false, indented: Bool = false) {
            let detail = goal.map { $0.type == .open ? String(localized: "Open", comment: "Step with no target") : $0.label } ?? ""
            lines.append(StepLine(id: lines.count, title: title, detail: detail, zone: zone,
                                  isRepeat: isRepeat, indented: indented))
        }
        if let wu = warmup { add(String(localized: "Warming-up"), wu.goal, wu.zone) }
        for b in blocks ?? [] {
            if b.iterations == 1 && b.steps.count == 1 {
                add(String(localized: "Loop", comment: "A single running step, the noun"), b.steps[0].goal, b.steps[0].zone)
            } else {
                add(String(localized: "\(b.iterations)x herhalen"), nil, nil, isRepeat: true)
                for s in b.steps {
                    add(s.purpose == .work ? String(localized: "Hard", comment: "Interval step: the hard part") : String(localized: "Herstel", comment: "Interval step: the recovery part"), s.goal, s.zone, indented: true)
                }
            }
        }
        if let cd = cooldown { add(String(localized: "Cooling-down"), cd.goal, cd.zone) }
        return lines
    }
}

struct StepLineView: View {
    let line: StepLine

    var body: some View {
        if line.isRepeat {
            Label(line.title, systemImage: "repeat")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.accent)
        } else {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Theme.zone(line.zone))
                    .frame(width: 4, height: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(line.detail)
                        .font(.system(.title3, design: .rounded).bold())
                }
                Spacer()
                if line.zone == nil {
                    Text("Geen alert").font(.caption).foregroundStyle(.tertiary)
                } else {
                    ZoneChip(zone: line.zone)
                }
            }
            .padding(.leading, line.indented ? 16 : 0)
        }
    }
}

// MARK: - Formatting

enum Format {
    /// The language the app runs in: "nl" or "en". Follows the iPhone; other languages get Dutch.
    static let language: String = Bundle.main.preferredLocalizations.first == "en" ? "en" : "nl"
    static var isEnglish: Bool { language == "en" }
    /// For dates and numbers, so they match the app's language and not only the iPhone's region.
    static let locale = Locale(identifier: isEnglish ? "en_GB" : "nl_NL")

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = format
        return f
    }

    private static let long = formatter("EEEE d MMMM")
    private static let short = formatter("EEE d MMM")
    private static let weekday = formatter("EEE")
    private static let dayMonth = formatter("d MMMM")

    /// "Donderdag 26 november"
    static func day(_ string: String) -> String {
        guard let date = ScheduleDates.day(string) else { return string }
        return capitalized(long.string(from: date))
    }

    /// "Do 26 nov"
    static func shortDay(_ date: Date) -> String {
        capitalized(short.string(from: date).replacingOccurrences(of: ".", with: ""))
    }

    static func shortDay(_ string: String) -> String {
        ScheduleDates.day(string).map(shortDay) ?? string
    }

    /// "Do"
    static func shortWeekday(_ date: Date) -> String {
        capitalized(weekday.string(from: date).replacingOccurrences(of: ".", with: ""))
    }

    /// "nog 18 dagen", "morgen", "vandaag", "geweest"
    static func countdown(to date: Date) -> String {
        let cal = ScheduleDates.calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: cal.startOfDay(for: date)).day ?? 0
        switch days {
        case ..<0: return String(localized: "geweest", comment: "Countdown: the date has passed")
        case 0: return String(localized: "vandaag!", comment: "Countdown")
        case 1: return String(localized: "morgen!", comment: "Countdown")
        default: return String(localized: "nog \(days) dagen", comment: "Countdown: days to go")
        }
    }

    /// "26 november"
    static func dayMonth(_ date: Date) -> String {
        dayMonth.string(from: date)
    }

    private static func capitalized(_ s: String) -> String {
        s.prefix(1).uppercased() + s.dropFirst()
    }
}

// MARK: - Workout row

struct WorkoutRow: View {
    let workout: PlannedWorkout
    let kind: WorkoutKind
    let isPast: Bool
    /// Nil hides the Watch status (for example in a preview).
    var onWatch: Bool? = nil
    /// Added without a date through Apple's preview.
    var custom = false
    /// The run you did for it, from Apple Health.
    var done: DoneRun? = nil

    var body: some View {
        HStack(spacing: 12) {
            KindIcon(kind: kind, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text(Format.shortDay(workout.date))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let done {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                    Text(done.short)
                }
                .font(.caption.bold())
                .foregroundStyle(Theme.accent)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Gedaan, \(done.short)")
            } else if let status {
                Text(status.text)
                    .font(.caption.bold())
                    .foregroundStyle(status.color)
            }
        }
        // What is behind you fades, except what you did.
        .opacity(isPast && done == nil ? 0.4 : 1)
    }

    private var displayName: String { workout.shownName }

    private var status: (text: String, color: Color)? {
        guard !isPast else { return nil }
        if custom, ScheduleDates.watchVisibleFrom(workout.date) != nil || onWatch != true {
            return (String(localized: "Bij workouts", comment: "Status: listed in the Workout app"), Theme.accent)
        }
        // Added workouts for later need no label; only today's says it is on the Watch.
        guard onWatch == true, ScheduleDates.watchVisibleFrom(workout.date) == nil else { return nil }
        return (String(localized: "Op Watch", comment: "Status: on the Apple Watch"), Theme.accent)
    }
}

// MARK: - Keyboard

extension View {
    /// Drag the screen down to put the keyboard away, like in Messages. No extra button.
    func keyboardHidesOnDrag() -> some View {
        scrollDismissesKeyboard(.interactively)
    }
}

extension PlannedWorkout {
    /// "Di 40 min" shows as "40 min", since the day is right below it.
    var shownName: String {
        let weekday = Format.shortDay(date).split(separator: " ").first.map(String.init) ?? ""
        guard !weekday.isEmpty, name.lowercased().hasPrefix(weekday.lowercased() + " ") else { return name }
        let rest = name.dropFirst(weekday.count + 1)
        return rest.prefix(1).uppercased() + rest.dropFirst()
    }
}

// MARK: - Goal style

/// The kind of goal, read from its name, for its colour and icon. Rondje does not store it,
/// so a goal you rename gets the colour of its new name.
enum GoalStyle {
    case trail, short, half, marathon, start, fit, race

    init(_ event: TrainingSchedule) {
        let n = event.name.lowercased()
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        if has("trail") {
            self = .trail
        } else if has("halve", "half", "21") {
            self = .half
        } else if has("marathon", "42") {
            self = .marathon
        } else if has("begin", "start") {
            self = .start
        } else if has("fit") {
            self = .fit
        } else if has("5 km", "5k", "10 km", "10k", "5 k", "10 k") {
            self = .short
        } else {
            self = .race
        }
    }

    /// The bright colour, for the numbers, the ring and the name on top. Like Apple Fitness:
    /// the cards stay dark grey and the colour is in what you read.
    var color: Color { Color(red: rgb.0, green: rgb.1, blue: rgb.2) }

    private var rgb: (Double, Double, Double) {
        switch self {
        case .trail: (0.20, 1.00, 0.45)
        case .short: (0.10, 0.75, 1.00)
        case .half: (1.00, 0.60, 0.00)
        case .marathon: (0.98, 0.07, 0.31) // Fitness pink-red
        case .start: (0.78, 0.45, 1.00)
        case .fit: (0.00, 0.95, 0.90)
        case .race: (0.66, 1.00, 0.00) // Rondje's lime
        }
    }

    var icon: String {
        switch self {
        case .trail: "mountain.2.fill"
        case .short: "figure.run"
        case .half: "medal.fill"
        case .marathon: "trophy.fill"
        case .start: "sparkles"
        case .fit: "heart.fill"
        case .race: "flag.checkered"
        }
    }
}

/// How far along a goal is: with Apple Health what you did, without it what is behind you.
struct GoalProgress {
    let count: Int
    let total: Int
    let fromHealth: Bool

    init(_ event: TrainingSchedule, done: [String: DoneRun], healthConnected: Bool) {
        total = event.workouts.count
        fromHealth = healthConnected
        count = healthConnected
            ? event.workouts.filter { done[$0.id] != nil }.count
            : event.workouts.filter { ScheduleDates.isPast($0.date) }.count
    }

    var share: Double { total == 0 ? 0 : min(1, Double(count) / Double(total)) }
    var label: Text { fromHealth ? Text("trainingen gedaan") : Text("trainingen geweest") }
}

/// A thin bar that fills up in the goal's colour.
struct GoalBar: View {
    let share: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.22))
                Capsule().fill(color)
                    .frame(width: max(share > 0 ? 6 : 0, geo.size.width * share))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// A ring that fills up in the goal's colour, like an Activity ring.
struct GoalRing: View {
    let share: Double
    let color: Color
    var size: CGFloat = 64
    var width: CGFloat = 11

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.22), lineWidth: width)
            Circle()
                .trim(from: 0, to: max(share, 0.001))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(share > 0 ? 1 : 0)
        }
        .frame(width: size, height: size)
        .padding(width / 2)
        .accessibilityHidden(true)
    }
}

/// A big number with a small word after it, like "916/550KCAL" in Apple Fitness.
func bigNumber(_ number: String, _ unit: String, size: CGFloat = 34) -> Text {
    Text(verbatim: number).font(.system(size: size, weight: .semibold, design: .rounded))
        + Text(verbatim: unit.uppercased()).font(.system(size: size * 0.55, weight: .semibold, design: .rounded))
}
