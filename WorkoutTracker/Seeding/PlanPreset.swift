import Foundation
import SwiftData

/// One-time prescription preset (sets, reps, weights, increments, rest, cardio targets).
/// Applied once on launch to the matching exercises of the active program, matched by day number
/// and exercise name. It never touches workout history and never runs again after it has been applied,
/// so later edits made in the app are kept.
enum PlanPreset {
    /// Change this id only to deliberately push a new preset.
    static let id = "2026-12-05-dummy-weights-v1"
    private static var appliedKey: String { "appliedPlanPreset.\(id)" }

    struct Entry {
        let name: String
        var sets: Int? = nil
        var minReps: Int? = nil
        var maxReps: Int? = nil
        var weight: Double? = nil
        var increment: Double? = nil
        var rest: Int? = nil
        var minutes: Int? = nil          // cardio target
        var plusMinutes: Int? = nil      // cardio progression step
        var distanceKm: Double? = nil
    }

    private static func lift(_ n: String, _ s: Int, _ lo: Int, _ hi: Int, _ w: Double, inc: Double, rest: Int) -> Entry {
        Entry(name: n, sets: s, minReps: lo, maxReps: hi, weight: w, increment: inc, rest: rest)
    }
    private static func bodyweight(_ n: String, _ s: Int, _ lo: Int, _ hi: Int) -> Entry {
        Entry(name: n, sets: s, minReps: lo, maxReps: hi, rest: 60)
    }
    private static func cardio(_ minutes: Int, km: Double? = nil) -> Entry {
        Entry(name: "Cardio", minutes: minutes, plusMinutes: 5, distanceKm: km)
    }

    /// Keyed by day number (1-based).
    static let days: [Int: [Entry]] = [
        1: [ // Back & Biceps – starting weights
            lift("Lat Pulldown",          3, 8, 12, 15, inc: 2.5, rest: 120),
            lift("Seated Cable Row",      3, 8, 12, 10, inc: 10,  rest: 90),
            lift("One-Arm Dumbbell Row",  3, 8, 12, 10, inc: 10,  rest: 90),
            lift("Straight-Arm Pulldown", 3, 10, 15, 10, inc: 10, rest: 60),
            lift("Cable Bicep Curl",      3, 10, 15, 10, inc: 10, rest: 60),
            lift("Preacher Curl",         3, 8, 12, 10, inc: 5,   rest: 60),
            lift("Hammer Curl",           3, 8, 12, 10, inc: 10,  rest: 60),
            cardio(10, km: 1.0),
        ],
        2: [ // Legs – starting weights
            bodyweight("Free Squat", 3, 12, 20),
            lift("Weighted Squat", 3, 6, 10, 20, inc: 2.5, rest: 90),
            lift("Leg Press",      3, 8, 12, 40, inc: 2.5, rest: 90),
            lift("Hip Abduction",  3, 10, 15, 25, inc: 2.5, rest: 60),
            lift("Leg Curl",       3, 10, 15, 15, inc: 2.5, rest: 60),
            lift("Calf Raises",    3, 12, 20, 20, inc: 2.5, rest: 60),
            cardio(10),
        ],
        3: [ // Chest & Triceps – starting weights
            bodyweight("Push-ups", 3, 8, 15),
            lift("Incline Dumbbell Press",     3, 8, 12, 10, inc: 1,   rest: 90),
            lift("Pec Deck Fly",               3, 10, 15, 20, inc: 2.5, rest: 60),
            lift("Flat Bench Press",           3, 6, 10, 30, inc: 2.5, rest: 90),
            lift("Cable Tricep Pushdown",      3, 10, 15, 15, inc: 2.5, rest: 60),
            lift("Two-Arm Dumbbell Extension", 3, 8, 12, 10, inc: 1,   rest: 60),
            bodyweight("Bench Dips", 3, 8, 15),
        ],
        4: [ // Cardio & Core
            cardio(15),
            bodyweight("Abs", 3, 12, 20),
            bodyweight("Side / Oblique Exercises", 3, 12, 20),
        ],
        5: [ // Shoulders – starting weights
            lift("Overhead Dumbbell Press", 3, 8, 12, 8,  inc: 1,   rest: 90),
            lift("Front Raises",            3, 10, 15, 4, inc: 1,   rest: 60),
            lift("Rear Delt Fly",           3, 10, 15, 4, inc: 1,   rest: 60),
            lift("Lateral Raises",          3, 10, 15, 4, inc: 1,   rest: 60),
            lift("Shrugs",                  3, 8, 12, 15, inc: 2.5, rest: 60),
            cardio(10),
        ],
    ]

    /// Returns the number of exercises updated (0 if already applied or nothing matched).
    @MainActor @discardableResult
    static func applyIfNeeded(in context: ModelContext, defaults: UserDefaults = .standard) throws -> Int {
        guard !defaults.bool(forKey: appliedKey) else { return 0 }

        var descriptor = FetchDescriptor<WorkoutProgram>(predicate: #Predicate { $0.isActive })
        descriptor.fetchLimit = 1
        guard let program = try context.fetch(descriptor).first else { return 0 }

        var updated = 0
        for template in program.orderedTemplates {
            guard let entries = days[template.order + 1] else { continue }
            var unused = template.orderedExercises
            for entry in entries {
                // First exercise on that day with the same name (case-insensitive) that hasn't been used yet.
                guard let i = unused.firstIndex(where: {
                    $0.name.caseInsensitiveCompare(entry.name) == .orderedSame
                }) else { continue }
                apply(entry, to: unused.remove(at: i))
                updated += 1
            }
        }
        try context.save()
        defaults.set(true, forKey: appliedKey)
        return updated
    }

    private static func apply(_ e: Entry, to ex: TemplateExercise) {
        switch ex.trackingMode {
        case .cardio:
            ex.targetDurationSeconds = e.minutes.map { $0 * 60 }
            ex.durationIncrementSeconds = e.plusMinutes.map { $0 * 60 }
            if let km = e.distanceKm { ex.targetDistance = km }
        case .weightReps, .bodyweightReps, .duration:
            ex.prescribedSets = e.sets
            ex.minReps = e.minReps
            ex.maxReps = e.maxReps
            if let w = e.weight { ex.startingWeight = w }
            if let inc = e.increment { ex.weightIncrement = inc }
            ex.restSeconds = e.rest
        }
    }
}
