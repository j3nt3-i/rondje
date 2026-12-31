import Foundation

// Decides what on the Watch no longer matches your plan. No WorkoutKit in here,
// so it can be checked on its own.

enum WatchTidy {
    /// One workout as the Watch has it.
    struct Slot: Equatable {
        let id: UUID
        /// Its day as "yyyy-MM-dd", or nil when the Watch gave no usable date.
        let day: String?
    }

    /// One workout as your plan has it now.
    struct Planned: Equatable {
        let day: String
        /// What it is made of, see WorkoutBuilder.print(for:).
        let print: String
    }

    enum Verdict: Equatable {
        /// Still right.
        case keep
        /// Over, or no longer in your plan.
        case takeOff
        /// An older version: the current one takes its place.
        case replace
    }

    /// One verdict per slot, in the same order.
    /// - plan: your workouts that may be on the Watch, by the id of their plan.
    /// - prints: what the app last put on the Watch, by the id of the plan.
    /// - today: "yyyy-MM-dd".
    static func verdicts(slots: [Slot], plan: [UUID: Planned], prints: [String: String], today: String) -> [Verdict] {
        var seen: Set<UUID> = []
        return slots.map { slot in
            if let day = slot.day, day < today { return .takeOff }
            guard let planned = plan[slot.id], planned.day >= today else { return .takeOff }
            // Twice on the Watch: one is enough.
            guard seen.insert(slot.id).inserted else { return .takeOff }
            let same = slot.day == planned.day && prints[slot.id.uuidString] == planned.print
            return same ? .keep : .replace
        }
    }
}
