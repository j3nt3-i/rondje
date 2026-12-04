import ActivityKit
import SwiftUI
import UserNotifications

// A reminder on the morning of each run, with a different line each time, and today's run on the
// lock screen as a Live Activity. Everything stays on the phone: reminders are local notifications.

/// Where a tap on a reminder or on the Live Activity takes you.
@MainActor
@Observable
final class Router {
    static let shared = Router()

    struct Target: Hashable {
        let workoutID: String
        /// Straight to the route's map.
        let map: Bool
    }

    var target: Target?

    func open(_ url: URL) {
        guard url.scheme == "rondje", url.host == "workout",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let id = items.first(where: { $0.name == "id" })?.value else { return }
        target = Target(workoutID: id, map: items.contains { $0.name == "map" })
    }
}

@MainActor
@Observable
final class Reminders: NSObject {
    static let shared = Reminders()

    private let defaults = UserDefaults.standard

    /// A reminder on the day of each run.
    var on: Bool { didSet { defaults.set(on, forKey: "reminders"); reschedule() } }
    /// When, in minutes after midnight.
    var minutes: Int { didSet { defaults.set(minutes, forKey: "reminderMinutes"); reschedule() } }
    /// Today's run on the lock screen.
    var liveActivity: Bool { didSet { defaults.set(liveActivity, forKey: "liveActivity"); liveActivityChanged() } }
    /// "Niet nu" on the sheet that offers reminders.
    var declined: Bool { didSet { defaults.set(declined, forKey: "remindersDeclined") } }
    private(set) var status: UNAuthorizationStatus = .notDetermined

    private var events: [TrainingSchedule] = []
    private var done: [String: DoneRun] = [:]
    private var scheduling: Task<Void, Never>?

    private static let prefix = "rondje."
    private static let runCategory = "rondje.run"
    private static let routeCategory = "rondje.run.route"
    private static let mapAction = "map"

    override init() {
        on = defaults.bool(forKey: "reminders")
        minutes = defaults.object(forKey: "reminderMinutes") as? Int ?? 7 * 60 + 30
        liveActivity = defaults.object(forKey: "liveActivity") as? Bool ?? true
        declined = defaults.bool(forKey: "remindersDeclined")
        super.init()
    }

    /// Before the app is done launching, so a tap on a reminder that started the app arrives.
    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let map = UNNotificationAction(identifier: Self.mapAction, title: String(localized: "Bekijk de route"),
                                       options: .foreground, icon: UNNotificationActionIcon(systemImageName: "map"))
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.runCategory, actions: [], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.routeCategory, actions: [map], intentIdentifiers: []),
        ])
    }

    /// The sheet that offers reminders: not when they are on or after "Niet nu". Also when you said no
    /// to the iPhone before: it then sends you to Settings, as the iPhone asks only once.
    var canAsk: Bool { !on && !declined && (status == .notDetermined || status == .denied) }

    /// Asks the phone, then turns reminders on when it may.
    func turnOn() async {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await refreshStatus()
        on = granted
    }

    func refreshStatus() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Your goal or its runs changed, or Apple Health found a run.
    func update(_ events: [TrainingSchedule], done: [String: DoneRun]) {
        // A goal you are only trying out reminds you of nothing.
        self.events = events.filter { !$0.isTrial }
        self.done = done
        reschedule()
        updateActivities()
    }

    /// Back in the app: maybe allowed in Settings meanwhile, and maybe it is a run day.
    func becameActive() {
        Task {
            await refreshStatus()
            reschedule()
            startToday()
        }
    }

    // MARK: - Reminders

    private func reschedule() {
        scheduling?.cancel()
        scheduling = Task { await schedule() }
    }

    private func schedule() async {
        let center = UNUserNotificationCenter.current()
        let ours = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)
        await refreshStatus()
        guard on, status == .authorized || status == .provisional, !Task.isCancelled else { return }

        let cal = ScheduleDates.calendar
        let now = Date()
        var planned: [(Date, UNNotificationRequest)] = []
        for e in events {
            for w in e.workouts where done[w.id] == nil {
                guard let day = ScheduleDates.day(w.date),
                      let at = cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                      at > now else { continue }
                planned.append((at, request(id: Self.prefix + w.id, at: at, content: content(w, in: e))))
            }
            // The evening before the race: a calm word, and early to bed.
            if let race = e.raceDate, let day = ScheduleDates.day(race),
               let before = cal.date(byAdding: .day, value: -1, to: day),
               let at = cal.date(bySettingHour: 20, minute: 0, second: 0, of: before), at > now {
                let c = UNMutableNotificationContent()
                c.title = Self.pick(Self.raceEveLines, day: race)
                c.body = String(localized: "Morgen is \(e.name). Leg je spullen klaar en ga op tijd naar bed.", comment: "Reminder the evening before the race; the goal name")
                c.sound = .default
                planned.append((at, request(id: Self.prefix + "eve." + e.name, at: at, content: c)))
            }
        }
        // The phone keeps 64 reminders per app: the next ones first.
        for (_, r) in planned.sorted(by: { $0.0 < $1.0 }).prefix(50) {
            guard !Task.isCancelled else { return }
            try? await center.add(r)
        }
    }

    private func request(id: String, at: Date, content: UNNotificationContent) -> UNNotificationRequest {
        let parts = ScheduleDates.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: at)
        return UNNotificationRequest(identifier: id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }

    private func content(_ w: PlannedWorkout, in e: TrainingSchedule) -> UNNotificationContent {
        let kind = WorkoutKind(w, scheduleName: e.name, raceDate: e.raceDate)
        let c = UNMutableNotificationContent()
        c.title = Self.line(kind, day: w.date)
        var body = "\(w.name): \(Self.summary(w))."
        if w.route != nil {
            body += " " + String(localized: "Je route staat klaar.", comment: "End of a reminder for a run with a GPX route")
        }
        c.body = body
        c.sound = .default
        c.categoryIdentifier = w.route != nil ? Self.routeCategory : Self.runCategory
        c.threadIdentifier = "rondje.runs"
        c.userInfo = ["workout": w.id]
        return c
    }

    /// A reminder like the real ones in a few seconds, for the next run.
    func sendExample() async {
        await refreshStatus()
        if status == .notDetermined { await turnOn() }
        guard status == .authorized || status == .provisional else { return }
        let next = events.flatMap { e in e.workouts.map { (e, $0) } }
            .filter { !ScheduleDates.isPast($0.1.date) && done[$0.1.id] == nil }
            .min { $0.1.date < $1.1.date }
        let c: UNNotificationContent
        if let (e, w) = next {
            c = content(w, in: e)
        } else {
            let m = UNMutableNotificationContent()
            m.title = Self.pick(Self.easyLines, day: ScheduleDates.string(.now))
            m.body = String(localized: "Zo ziet je herinnering eruit op de dag van een training.")
            m.sound = .default
            c = m
        }
        let r = UNNotificationRequest(identifier: "example." + UUID().uuidString, content: c,
                                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))
        try? await UNUserNotificationCenter.current().add(r)
    }

    // MARK: - Live Activity

    private typealias RunActivity = Activity<RunActivityAttributes>

    /// Today's run that is not done yet, from your goal.
    private var today: (TrainingSchedule, PlannedWorkout)? {
        let day = ScheduleDates.string(.now)
        for e in events {
            if let w = e.workouts.first(where: { $0.date == day && done[$0.id] == nil }) { return (e, w) }
        }
        return nil
    }

    /// Puts today's run on the lock screen, unless it is there already.
    func startToday() {
        guard liveActivity, ActivityAuthorizationInfo().areActivitiesEnabled, let (e, w) = today else { return }
        let running = RunActivity.activities
        if running.contains(where: { $0.attributes.workoutID == w.id && $0.activityState == .active }) { return }
        for a in running { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        let kind = WorkoutKind(w, scheduleName: e.name, raceDate: e.raceDate)
        let attributes = RunActivityAttributes(workoutID: w.id, name: w.name, summary: Self.summary(w),
                                               icon: kind.icon, tint: Self.tint(kind), hasRoute: w.route != nil)
        let cal = ScheduleDates.calendar
        let endOfDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: .now))
        _ = try? RunActivity.request(attributes: attributes,
                                     content: ActivityContent(state: .init(), staleDate: endOfDay))
    }

    /// Done runs say so for a moment and go; runs of another day go at once.
    private func updateActivities() {
        let day = ScheduleDates.string(.now)
        let all = events.flatMap(\.workouts)
        for a in RunActivity.activities {
            let id = a.attributes.workoutID
            guard let w = all.first(where: { $0.id == id }), w.date == day else {
                Task { await a.end(nil, dismissalPolicy: .immediate) }
                continue
            }
            if done[id] != nil, !a.content.state.done {
                Task {
                    await a.end(ActivityContent(state: .init(done: true), staleDate: nil),
                                dismissalPolicy: .after(.now.addingTimeInterval(30 * 60)))
                }
            }
        }
    }

    private func liveActivityChanged() {
        if liveActivity {
            startToday()
        } else {
            for a in RunActivity.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        }
    }

    // MARK: - Words

    private static func summary(_ w: PlannedWorkout) -> String {
        WorkoutText.text(for: w, zones: false, separator: " · ")
    }

    private static func tint(_ kind: WorkoutKind) -> String {
        switch kind {
        case .easy: "easy"
        case .intervals: "intervals"
        case .hills: "hills"
        case .race: "race"
        }
    }

    private static func line(_ kind: WorkoutKind, day: String) -> String {
        switch kind {
        case .easy: pick(easyLines, day: day)
        case .intervals: pick(intervalLines, day: day)
        case .hills: pick(hillLines, day: day)
        case .race: pick(raceLines, day: day)
        }
    }

    /// The same line for a day every time it is planned again, and the next line on the next day.
    private static func pick(_ lines: [String], day: String) -> String {
        let n = Int((ScheduleDates.day(day) ?? .now).timeIntervalSinceReferenceDate / 86_400)
        return lines[((n % lines.count) + lines.count) % lines.count]
    }

    private static let easyLines = [
        String(localized: "Vandaag lekker rustig. Praten moet kunnen.", comment: "Reminder title for an easy run"),
        String(localized: "Je benen hebben zin in een rondje.", comment: "Reminder title for an easy run"),
        String(localized: "Geen haast vandaag. Gewoon lekker lopen.", comment: "Reminder title for an easy run"),
        String(localized: "Tijd voor kilometers met een glimlach.", comment: "Reminder title for an easy run"),
        String(localized: "Zone 2 belt. Neem je op?", comment: "Reminder title for an easy run"),
        String(localized: "Rustig rondje, grote winst.", comment: "Reminder title for an easy run"),
        String(localized: "Vandaag wint de schildpad.", comment: "Reminder title for an easy run"),
        String(localized: "Schoenen aan, tempo uit.", comment: "Reminder title for an easy run"),
    ]

    private static let intervalLines = [
        String(localized: "Intervaldag! Je stopwatch heeft er zin in.", comment: "Reminder title for an interval run"),
        String(localized: "Vandaag mag het even pijn doen. Een beetje.", comment: "Reminder title for an interval run"),
        String(localized: "Hard, rustig, hard, rustig. Je kent het riedeltje.", comment: "Reminder title for an interval run"),
        String(localized: "Vandaag train je je snelle benen.", comment: "Reminder title for an interval run"),
        String(localized: "Even diep gaan. Daarna mag je trots zijn.", comment: "Reminder title for an interval run"),
        String(localized: "De herhalingen staan klaar. Jij ook?", comment: "Reminder title for an interval run"),
        String(localized: "Snel worden oefen je. Vandaag dus.", comment: "Reminder title for an interval run"),
    ]

    private static let hillLines = [
        String(localized: "Heuvels vandaag. Omhoog is ook vooruit.", comment: "Reminder title for a hill run"),
        String(localized: "Bergop trainen, bergaf genieten.", comment: "Reminder title for a hill run"),
        String(localized: "Vandaag maak je vrienden met een helling.", comment: "Reminder title for a hill run"),
        String(localized: "Kuiten, maak je klaar.", comment: "Reminder title for a hill run"),
        String(localized: "Elke heuvel van vandaag scheelt straks op de route.", comment: "Reminder title for a hill run"),
        String(localized: "Klimmen maakt sterk. En een beetje moe.", comment: "Reminder title for a hill run"),
    ]

    private static let raceLines = [
        String(localized: "Het is zover. Vandaag is de grote dag!", comment: "Reminder title on race day"),
        String(localized: "Racedag! Alles wat je trainde komt nu samen.", comment: "Reminder title on race day"),
        String(localized: "Startnummer op, schoenen aan. Zet hem op!", comment: "Reminder title on race day"),
        String(localized: "Vandaag loop je je race. Geniet ervan.", comment: "Reminder title on race day"),
    ]

    private static let raceEveLines = [
        String(localized: "Morgen is het zover!", comment: "Reminder title the evening before the race"),
        String(localized: "Nog één nachtje slapen.", comment: "Reminder title the evening before the race"),
        String(localized: "Het werk is gedaan. Morgen is het feest.", comment: "Reminder title the evening before the race"),
    ]
}

extension Reminders: UNUserNotificationCenterDelegate {
    /// Also when Rondje is open, for example the example reminder.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// A tap opens the run, "Bekijk de route" its map.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["workout"] as? String else { return }
        let map = response.actionIdentifier == "map"
        await MainActor.run {
            Router.shared.target = Router.Target(workoutID: id, map: map)
        }
    }
}
