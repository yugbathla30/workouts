import Foundation
import SwiftData

/// Creates the default 5-day split exactly once per install.
///
/// Guard rails (any one of these prevents seeding):
///  1. An `AppState` row records that a plan was already seeded (persisted in the same store as the plan).
///  2. Any `WorkoutProgram` already exists (e.g. data restored/migrated without an AppState row).
///
/// Because of (1), deleting every workout later does NOT bring the default plan back,
/// and user edits are never overwritten.
enum DefaultPlanSeeder {

    @discardableResult
    @MainActor
    static func seedIfNeeded(in context: ModelContext) throws -> Bool {
        let state = try fetchOrCreateState(in: context)

        if state.seededPlanVersion > 0 { return false }

        let existingPrograms = try context.fetchCount(FetchDescriptor<WorkoutProgram>())
        if existingPrograms > 0 {
            // Data exists but bookkeeping is missing – record it and leave the user's data alone.
            state.seededPlanVersion = DefaultPlan.version
            state.seededAt = state.seededAt ?? Date()
            try context.save()
            return false
        }

        insertDefaultProgram(into: context)
        state.seededPlanVersion = DefaultPlan.version
        state.seededAt = Date()
        try context.save()
        return true
    }

    /// Builds the program graph. Exposed for tests and for a future "Add default split again" action.
    @discardableResult
    static func insertDefaultProgram(into context: ModelContext, makeActive: Bool = true) -> WorkoutProgram {
        if makeActive {
            // Only one active program at a time.
            if let programs = try? context.fetch(FetchDescriptor<WorkoutProgram>()) {
                programs.forEach { $0.isActive = false }
            }
        }

        let program = WorkoutProgram(name: DefaultPlan.programName, isActive: makeActive,
                                     isDefaultSeed: true, scheduleMode: .sequential)
        context.insert(program)

        for (dayIndex, day) in DefaultPlan.days.enumerated() {
            let template = WorkoutTemplate(name: day.name, category: day.category, order: dayIndex)
            context.insert(template)
            template.program = program

            for (exIndex, seed) in day.exercises.enumerated() {
                let ex = TemplateExercise(
                    name: seed.name,
                    order: exIndex,
                    trackingMode: seed.mode,
                    primaryMuscle: seed.primary,
                    secondaryMuscles: seed.secondary,
                    suggestedSets: seed.suggestion?.sets,
                    suggestedMinReps: seed.suggestion?.minReps,
                    suggestedMaxReps: seed.suggestion?.maxReps
                )
                // Prescription fields intentionally left nil: the user configures real values.
                context.insert(ex)
                ex.template = template
            }
        }
        return program
    }

    private static func fetchOrCreateState(in context: ModelContext) throws -> AppState {
        var descriptor = FetchDescriptor<AppState>()
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first { return existing }
        let state = AppState()
        context.insert(state)
        return state
    }
}
