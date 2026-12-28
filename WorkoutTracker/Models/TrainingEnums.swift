import Foundation

/// How an exercise is logged. Not every movement is weight × reps.
enum TrackingMode: String, CaseIterable, Codable, Identifiable {
    /// External load × repetitions (bench press, curls, leg press…)
    case weightReps
    /// Bodyweight repetitions, with optional added load (push-ups, dips, free squats)
    case bodyweightReps
    /// Timed holds or timed sets (planks, side planks, dead hangs)
    case duration
    /// Cardio: duration, optional distance, level/incline and calories
    case cardio

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .weightReps:     return "Weight × Reps"
        case .bodyweightReps: return "Bodyweight Reps"
        case .duration:       return "Timed"
        case .cardio:         return "Cardio"
        }
    }

    /// Whether volume (weight × reps) is meaningful for this mode.
    var usesLoad: Bool { self == .weightReps || self == .bodyweightReps }
    var usesReps: Bool { self == .weightReps || self == .bodyweightReps }
}

enum MuscleGroup: String, CaseIterable, Codable, Identifiable {
    case chest, upperBack, lats, traps, lowerBack
    case frontDelts, sideDelts, rearDelts
    case biceps, triceps, forearms
    case quads, hamstrings, glutes, adductors, abductors, calves
    case abs, obliques
    case cardiovascular, fullBody

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chest: return "Chest"
        case .upperBack: return "Upper Back"
        case .lats: return "Lats"
        case .traps: return "Traps"
        case .lowerBack: return "Lower Back"
        case .frontDelts: return "Front Delts"
        case .sideDelts: return "Side Delts"
        case .rearDelts: return "Rear Delts"
        case .biceps: return "Biceps"
        case .triceps: return "Triceps"
        case .forearms: return "Forearms"
        case .quads: return "Quads"
        case .hamstrings: return "Hamstrings"
        case .glutes: return "Glutes"
        case .adductors: return "Adductors"
        case .abductors: return "Abductors"
        case .calves: return "Calves"
        case .abs: return "Abs"
        case .obliques: return "Obliques"
        case .cardiovascular: return "Cardiovascular"
        case .fullBody: return "Full Body"
        }
    }
}

/// Calendar weekday numbers match `Calendar.component(.weekday)` (1 = Sunday … 7 = Saturday).
enum Weekday: Int, CaseIterable, Codable, Identifiable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday
    var id: Int { rawValue }

    var shortName: String {
        Calendar.current.shortWeekdaySymbols[rawValue - 1]
    }

    /// Monday-first ordering for pickers.
    static var mondayFirst: [Weekday] {
        [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
    }
}

enum ScheduleMode: String, Codable, CaseIterable {
    /// Day 1 → Day 2 → … → Day N → Day 1. Calendar days in between are simply rest/unscheduled.
    case sequential
    /// User-assigned weekdays. Days with no assignment are rest days, never "missed".
    case weekdays
}
