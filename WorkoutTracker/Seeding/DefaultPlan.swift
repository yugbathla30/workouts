import Foundation

/// My personal 5-day split. This is *seed data only* – it is written to SwiftData once
/// and from then on the database is the single source of truth. The UI never reads this file.
///
/// No weights, set counts or rep targets are set here. `suggestion` values are optional
/// hints the user can accept or ignore in the exercise editor.
enum DefaultPlan {
    /// Bump only if a *new* plan should be offered to new installs. Existing users are never re-seeded.
    static let version = 1
    static let programName = "My 5-Day Split"

    struct Suggestion {
        let sets: Int
        let minReps: Int
        let maxReps: Int
    }

    struct Exercise {
        let name: String
        let mode: TrackingMode
        let primary: MuscleGroup
        let secondary: [MuscleGroup]
        let suggestion: Suggestion?

        init(_ name: String, _ mode: TrackingMode = .weightReps,
             primary: MuscleGroup, secondary: [MuscleGroup] = [], suggest: Suggestion? = nil) {
            self.name = name
            self.mode = mode
            self.primary = primary
            self.secondary = secondary
            self.suggestion = suggest
        }
    }

    struct Day {
        let name: String
        let category: String
        let exercises: [Exercise]
    }

    // Suggested ranges (only applied if the user taps "Use suggestion")
    private static let compound   = Suggestion(sets: 3, minReps: 6,  maxReps: 10)
    private static let hypertrophy = Suggestion(sets: 3, minReps: 8,  maxReps: 12)
    private static let isolation  = Suggestion(sets: 3, minReps: 10, maxReps: 15)
    private static let highRep    = Suggestion(sets: 3, minReps: 12, maxReps: 20)
    private static let bodyweight = Suggestion(sets: 3, minReps: 8,  maxReps: 15)

    private static func cardio() -> Exercise {
        Exercise("Cardio", .cardio, primary: .cardiovascular)
    }

    static let days: [Day] = [
        Day(name: "Back & Biceps", category: "Back / Biceps", exercises: [
            Exercise("Lat Pulldown",          primary: .lats,     secondary: [.biceps, .rearDelts], suggest: hypertrophy),
            Exercise("Seated Cable Row",      primary: .upperBack, secondary: [.lats, .biceps, .rearDelts], suggest: hypertrophy),
            Exercise("One-Arm Dumbbell Row",  primary: .lats,     secondary: [.upperBack, .biceps], suggest: hypertrophy),
            Exercise("Straight-Arm Pulldown", primary: .lats,     secondary: [.triceps], suggest: isolation),
            Exercise("Cable Bicep Curl",      primary: .biceps,   secondary: [.forearms], suggest: isolation),
            Exercise("Preacher Curl",         primary: .biceps,   secondary: [.forearms], suggest: hypertrophy),
            Exercise("Hammer Curl",           primary: .biceps,   secondary: [.forearms], suggest: hypertrophy),
            cardio(),
        ]),
        Day(name: "Legs", category: "Legs", exercises: [
            Exercise("Free Squat", .bodyweightReps, primary: .quads, secondary: [.glutes], suggest: highRep),
            Exercise("Weighted Squat", primary: .quads,      secondary: [.glutes, .hamstrings, .lowerBack], suggest: compound),
            Exercise("Leg Press",      primary: .quads,      secondary: [.glutes, .hamstrings], suggest: hypertrophy),
            Exercise("Hip Abduction",  primary: .abductors,  secondary: [.glutes], suggest: isolation),
            Exercise("Leg Curl",       primary: .hamstrings, secondary: [.calves], suggest: isolation),
            Exercise("Calf Raises",    primary: .calves,     suggest: highRep),
            cardio(),
        ]),
        Day(name: "Chest & Triceps", category: "Chest / Triceps", exercises: [
            Exercise("Push-ups", .bodyweightReps, primary: .chest, secondary: [.triceps, .frontDelts], suggest: bodyweight),
            Exercise("Incline Dumbbell Press",      primary: .chest,   secondary: [.frontDelts, .triceps], suggest: hypertrophy),
            Exercise("Pec Deck Fly",                primary: .chest,   secondary: [.frontDelts], suggest: isolation),
            Exercise("Flat Bench Press",            primary: .chest,   secondary: [.triceps, .frontDelts], suggest: compound),
            Exercise("Cable Tricep Pushdown",       primary: .triceps, suggest: isolation),
            Exercise("Two-Arm Dumbbell Extension",  primary: .triceps, suggest: hypertrophy),
            Exercise("Bench Dips", .bodyweightReps, primary: .triceps, secondary: [.chest, .frontDelts], suggest: bodyweight),
        ]),
        Day(name: "Cardio & Core", category: "Cardio / Abs / Obliques", exercises: [
            cardio(),
            // Placeholders – rename or add crunches, leg raises, planks, Russian twists, woodchoppers…
            Exercise("Abs", .bodyweightReps, primary: .abs, suggest: highRep),
            Exercise("Side / Oblique Exercises", .bodyweightReps, primary: .obliques, secondary: [.abs], suggest: highRep),
        ]),
        Day(name: "Shoulders", category: "Shoulders / Traps", exercises: [
            Exercise("Overhead Dumbbell Press", primary: .frontDelts, secondary: [.sideDelts, .triceps], suggest: hypertrophy),
            Exercise("Front Raises",   primary: .frontDelts, suggest: isolation),
            Exercise("Rear Delt Fly",  primary: .rearDelts,  secondary: [.upperBack], suggest: isolation),
            Exercise("Lateral Raises", primary: .sideDelts,  secondary: [.traps], suggest: isolation),
            Exercise("Shrugs",         primary: .traps,      secondary: [.forearms], suggest: hypertrophy),
            cardio(),
        ]),
    ]
}
