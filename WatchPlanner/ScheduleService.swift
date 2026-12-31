import Foundation
import WorkoutKit

// Talks to WorkoutScheduler: authorize, clear, schedule, and read back.

struct ScheduleResult {
    var scheduled: Int
    var skippedPast: Int
    var overLimit: Int
    var limit: Int
    var missing: [String]
}

enum ScheduleServiceError: LocalizedError {
    case notSupported
    case notAuthorized
    case nothingToSchedule
    case invalidDate(String)

    var errorDescription: String? {
        switch self {
        case .notSupported:
            return String(localized: "Plannen werkt hier niet. Je hebt een iPhone met een gekoppelde Apple Watch nodig.")
        case .notAuthorized:
            return String(localized: "Geen toestemming om trainingen te plannen. Zet het aan in Instellingen > Watch Planner.")
        case .nothingToSchedule:
            return String(localized: "Er staan geen trainingen meer op de planning vanaf vandaag.")
        case .invalidDate(let name):
            return String(localized: "\"\(name)\" heeft een ongeldige datum of tijd.")
        }
    }
}

/// One workout as WorkoutKit reports it on the Watch.
struct WatchItem: Identifiable {
    let id: String
    let name: String
    let date: Date?
    let complete: Bool
    let workoutID: String?   // matching PlannedWorkout.id, if we still have it
}

@MainActor
final class ScheduleService {
    private let scheduler = WorkoutScheduler.shared

    /// What is on the Watch right now (only workouts this app scheduled),
    /// matched against our events where possible.
    func watchItems(events: [TrainingSchedule]) async -> [WatchItem] {
        guard WorkoutScheduler.isSupported, await Self.isAuthorized() else { return [] }
        var byPlanID: [UUID: PlannedWorkout] = [:]
        for w in events.flatMap(\.workouts) {
            byPlanID[WorkoutBuilder.plan(for: w).id] = w
        }
        return await scheduler.scheduledWorkouts.map { item in
            let known = byPlanID[item.plan.id]
            var name = known?.name ?? String(localized: "Training")
            if case .custom(let custom) = item.plan.workout, let display = custom.displayName {
                name = display
            }
            return WatchItem(
                id: "\(item.plan.id)-\(item.date.year ?? 0)-\(item.date.month ?? 0)-\(item.date.day ?? 0)",
                name: name,
                date: ScheduleDates.calendar.date(from: item.date),
                complete: item.complete,
                workoutID: known?.id
            )
        }
        .sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }

    // WorkoutKit's AuthorizationState is not Sendable, so keep it off the main actor.
    nonisolated private static func isAuthorized() async -> Bool {
        await WorkoutScheduler.shared.authorizationState == .authorized
    }

    nonisolated private static func authorize() async -> Bool {
        let scheduler = WorkoutScheduler.shared
        if await scheduler.authorizationState == .notDetermined {
            return await scheduler.requestAuthorization() == .authorized
        }
        return await scheduler.authorizationState == .authorized
    }

    /// What the app last put on the Watch, by the id of the plan. WorkoutKit hands back a
    /// plan but not the workout it was made from, so this is how the app sees that the
    /// Watch still has an older version.
    private var prints: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "watchPrints") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "watchPrints") }
    }

    /// Takes these workouts off the Watch, for example after deleting them.
    func remove(_ workouts: [PlannedWorkout]) async {
        guard WorkoutScheduler.isSupported, await Self.isAuthorized() else { return }
        let ids = Set(workouts.map { WorkoutBuilder.stableID(for: $0) })
        await takeOff { ids.contains($0.plan.id) }
        var left = prints
        for id in ids { left[id.uuidString] = nil }
        prints = left
    }

    /// remove(_:at:) needs the exact plan and date a workout was scheduled with, and says
    /// nothing when it finds no match. So remove, check, and if some are still there,
    /// clear everything and put the others back. Returns how many it took off.
    @discardableResult
    private func takeOff(_ isTarget: (ScheduledWorkoutPlan) -> Bool) async -> Int {
        let targets = await scheduler.scheduledWorkouts.filter(isTarget)
        guard !targets.isEmpty else { return 0 }
        // First with the date as the Watch has it, then with a clean one.
        for s in targets { await scheduler.remove(s.plan, at: s.date) }
        var left = await scheduler.scheduledWorkouts
        if left.contains(where: isTarget) {
            for s in left where isTarget(s) { await scheduler.remove(s.plan, at: Self.clean(s.date)) }
            left = await scheduler.scheduledWorkouts
        }
        if left.contains(where: isTarget) {
            let others = left.filter { !isTarget($0) }
            await scheduler.removeAllWorkouts()
            for s in others { await scheduler.schedule(s.plan, at: Self.clean(s.date)) }
        }
        return targets.count
    }

    /// Makes the Watch match your plan again: takes off what is over and what is no longer
    /// in your plan, and puts the current version in place of an older one. A goal you are
    /// trying out has nothing on the Watch. Returns how many it took off or replaced.
    @discardableResult
    func tidy(events: [TrainingSchedule], now: Date = .now) async -> Int {
        guard WorkoutScheduler.isSupported, await Self.isAuthorized() else { return 0 }
        var workouts: [UUID: (workout: PlannedWorkout, time: String)] = [:]
        for e in events where !e.isTrial {
            for w in e.workouts { workouts[WorkoutBuilder.stableID(for: w)] = (w, e.defaultTime) }
        }
        let plan = workouts.mapValues { WatchTidy.Planned(day: $0.workout.date, print: WorkoutBuilder.print(for: $0.workout)) }

        func day(_ s: ScheduledWorkoutPlan) -> String? {
            ScheduleDates.calendar.date(from: s.date).map(ScheduleDates.string)
        }
        func key(_ s: ScheduledWorkoutPlan) -> String {
            let c = Self.clean(s.date)
            return "\(s.plan.id) \(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0) \(c.hour ?? 0):\(c.minute ?? 0)"
        }
        let scheduled = await scheduler.scheduledWorkouts
        let verdicts = WatchTidy.verdicts(slots: scheduled.map { WatchTidy.Slot(id: $0.plan.id, day: day($0)) },
                                          plan: plan, prints: prints, today: ScheduleDates.string(now))
        var going: Set<String> = []
        var kept: Set<UUID> = []
        var fresh: [(id: UUID, plan: WorkoutPlan, when: DateComponents, print: String)] = []
        for (s, verdict) in zip(scheduled, verdicts) {
            switch verdict {
            case .keep:
                kept.insert(s.plan.id)
            case .takeOff:
                going.insert(key(s))
            case .replace:
                going.insert(key(s))
                if let w = workouts[s.plan.id], let when = ScheduleDates.components(day: w.workout.date, time: w.time) {
                    fresh.append((s.plan.id, WorkoutBuilder.plan(for: w.workout), when, WorkoutBuilder.print(for: w.workout)))
                }
            }
        }
        guard !going.isEmpty else { return 0 }

        await takeOff { going.contains(key($0)) }
        for f in fresh { await scheduler.schedule(f.plan, at: f.when) }

        // Remember only what is on the Watch now.
        var left = prints.filter { id, _ in kept.contains { $0.uuidString == id } }
        for f in fresh { left[f.id.uuidString] = f.print }
        prints = left
        return going.count
    }

    /// Takes everything this app put on the Watch off it. Returns how many went.
    func clearAll() async throws -> Int {
        guard WorkoutScheduler.isSupported else { throw ScheduleServiceError.notSupported }
        guard await Self.isAuthorized() else { throw ScheduleServiceError.notAuthorized }
        let count = await scheduler.scheduledWorkouts.count
        await scheduler.removeAllWorkouts()
        prints = [:]
        return count
    }

    /// Only year, month, day, hour and minute.
    private static func clean(_ c: DateComponents) -> DateComponents {
        DateComponents(year: c.year, month: c.month, day: c.day, hour: c.hour ?? 0, minute: c.minute ?? 0)
    }

    /// Adds these workouts to the Watch without touching the rest. Replaces them if they were there.
    func add(_ workouts: [PlannedWorkout], time: String) async throws -> ScheduleResult {
        guard WorkoutScheduler.isSupported else { throw ScheduleServiceError.notSupported }
        guard await Self.authorize() else { throw ScheduleServiceError.notAuthorized }

        let upcoming = workouts.filter { !ScheduleDates.isPast($0.date) }.sorted { $0.date < $1.date }
        guard !upcoming.isEmpty else { throw ScheduleServiceError.nothingToSchedule }

        var plans: [(PlannedWorkout, WorkoutPlan, DateComponents)] = []
        for w in upcoming {
            guard let when = ScheduleDates.components(day: w.date, time: time) else {
                throw ScheduleServiceError.invalidDate(w.name)
            }
            plans.append((w, WorkoutBuilder.plan(for: w), when))
        }

        let ids = Set(plans.map(\.1.id))
        let current = await scheduler.scheduledWorkouts
        let others = current.filter { !ids.contains($0.plan.id) }.count
        let limit = WorkoutScheduler.maxAllowedScheduledWorkoutCount
        let room = max(0, limit - others)

        // An older version of the same workout goes first, or the Watch keeps it.
        await takeOff { ids.contains($0.plan.id) }
        for (_, plan, when) in plans.prefix(room) {
            await scheduler.schedule(plan, at: when)
        }

        let landed = Set(await scheduler.scheduledWorkouts.map(\.plan.id))
        let tried = Array(plans.prefix(room))
        var known = prints
        for id in ids { known[id.uuidString] = nil }
        for (w, plan, _) in tried where landed.contains(plan.id) { known[plan.id.uuidString] = WorkoutBuilder.print(for: w) }
        prints = known
        let missing = tried.filter { !landed.contains($0.1.id) }.map(\.0.name)
        return ScheduleResult(
            scheduled: tried.count - missing.count,
            skippedPast: workouts.count - upcoming.count,
            overLimit: plans.count - tried.count,
            limit: limit,
            missing: missing
        )
    }
}
