import SwiftUI

// Shared Watch state for all screens: what is on the Watch, and adding or removing workouts.

@MainActor
@Observable
final class Planner {
    var watchItems: [WatchItem] = []
    var isBusy = false
    var message: Message?

    private let service = ScheduleService()

    var onWatchIDs: Set<String> { Set(watchItems.compactMap(\.workoutID)) }

    /// A goal you are trying out never has anything on the Watch, also when a workout of your own
    /// goal on the Watch has the same name and day.
    func onWatch(_ id: String, in event: TrainingSchedule) -> Bool {
        !event.isTrial && onWatchIDs.contains(id)
    }

    /// Workouts added without a date through Apple's preview. The app cannot see the
    /// Watch's own workouts, so this is what the user told us.
    private(set) var customIDs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "customWorkouts") ?? [])

    func setCustom(_ id: String, _ added: Bool) {
        if added { customIDs.insert(id) } else { customIDs.remove(id) }
        UserDefaults.standard.set(Array(customIDs), forKey: "customWorkouts")
    }

    private var isTidying = false

    /// Reads what is on the Watch, and first takes off what is over.
    func refresh(_ events: [TrainingSchedule]) async {
        if !isBusy, !isTidying {
            isTidying = true
            _ = await service.clearPast()
            isTidying = false
        }
        watchItems = await service.watchItems(events: events)
    }

    /// Takes everything Rondje put on the Watch off it. Your plan stays as it is.
    func clearWatch(events: [TrainingSchedule]) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let gone = try await service.clearAll()
            watchItems = await service.watchItems(events: events)
            var lines = [gone == 0
                ? String(localized: "Rondje had niets op je Watch staan.")
                : String(localized: "\(gone) trainingen van je Watch gehaald. Je schema in Rondje blijft staan.")]
            if !customIDs.isEmpty {
                lines.append(String(localized: "Wat je bij je eigen workouts hebt gezet, staat in Workout zelf. Dat haal je op je Watch weg."))
            }
            message = Message(title: gone == 0 ? String(localized: "Je Watch was al leeg") : String(localized: "Van je Watch gehaald"),
                              text: lines.joined(separator: "\n\n"))
        } catch {
            message = Message(title: String(localized: "Leegmaken lukt niet"), text: error.localizedDescription)
        }
    }

    /// Puts these workouts of this goal on the Watch, next to what is already there.
    /// Not for a goal you are trying out.
    func put(_ workouts: [PlannedWorkout], in event: TrainingSchedule, title: String, events: [TrainingSchedule]) async {
        guard !isBusy, !event.isTrial else { return }
        let time = event.defaultTime
        isBusy = true
        defer { isBusy = false }
        do {
            let r = try await service.add(workouts, time: time)
            await refresh(events)
            var m = Message(r)
            m.title = title
            message = m
        } catch {
            message = Message(title: String(localized: "Toevoegen lukt niet"), text: error.localizedDescription)
        }
    }

    /// Takes these workouts of this goal off the Watch. A goal you are trying out has nothing there,
    /// so this leaves the Watch alone, also for workouts with the same name and day as yours.
    func remove(_ workouts: [PlannedWorkout], in event: TrainingSchedule, events: [TrainingSchedule]) async {
        let time = event.defaultTime
        for w in workouts where onWatch(w.id, in: event) {
            await service.remove(w, time: time)
        }
        await refresh(events)
    }
}

struct Message: Identifiable {
    let id = UUID()
    var title: String
    var text: String
}

extension Message {
    init(_ r: ScheduleResult) {
        var lines = [String(localized: "\(r.scheduled) trainingen toegevoegd."),
                     String(localized: "Elke training verschijnt op de dag zelf bovenaan in Workout op je Watch, in het blok Rondje. In de Watch-app op je iPhone zie je wat de komende 7 dagen klaarstaat.")]
        if r.skippedPast > 0 {
            lines.append(String(localized: "\(r.skippedPast) overgeslagen omdat ze al geweest zijn."))
        }
        if r.overLimit > 0 {
            lines.append(String(localized: "Let op: je Watch kan er maar \(r.limit) tegelijk hebben. De eerste \(r.limit) staan erop, \(r.overLimit) nog niet. Voeg de rest later toe."))
        }
        if !r.missing.isEmpty {
            lines.append(String(localized: "Niet gelukt: \(r.missing.joined(separator: ", "))."))
        }
        self.init(title: r.missing.isEmpty ? String(localized: "Toegevoegd") : String(localized: "Deels gelukt"), text: lines.joined(separator: "\n\n"))
    }
}
