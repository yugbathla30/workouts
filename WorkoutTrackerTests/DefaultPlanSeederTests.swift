import XCTest
import SwiftData
@testable import WorkoutTracker

@MainActor
final class DefaultPlanSeederTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: WorkoutTrackerApp.schema, configurations: config)
        return ModelContext(container)
    }

    func testFirstLaunchCreatesFiveDaysInExactOrder() throws {
        let ctx = try makeContext()
        XCTAssertTrue(try DefaultPlanSeeder.seedIfNeeded(in: ctx))

        let programs = try ctx.fetch(FetchDescriptor<WorkoutProgram>())
        XCTAssertEqual(programs.count, 1)
        let program = try XCTUnwrap(programs.first)
        XCTAssertTrue(program.isActive)
        XCTAssertEqual(program.scheduleMode, .sequential)

        let days = program.orderedTemplates
        XCTAssertEqual(days.map(\.name), ["Back & Biceps", "Legs", "Chest & Triceps", "Cardio & Core", "Shoulders"])
        XCTAssertEqual(days[0].orderedExercises.map(\.name), [
            "Lat Pulldown", "Seated Cable Row", "One-Arm Dumbbell Row", "Straight-Arm Pulldown",
            "Cable Bicep Curl", "Preacher Curl", "Hammer Curl", "Cardio"])
        XCTAssertEqual(days[1].orderedExercises.map(\.name), [
            "Free Squat", "Weighted Squat", "Leg Press", "Hip Abduction", "Leg Curl", "Calf Raises", "Cardio"])
        XCTAssertEqual(days[2].orderedExercises.map(\.name), [
            "Push-ups", "Incline Dumbbell Press", "Pec Deck Fly", "Flat Bench Press",
            "Cable Tricep Pushdown", "Two-Arm Dumbbell Extension", "Bench Dips"])
        XCTAssertEqual(days[3].orderedExercises.map(\.name), ["Cardio", "Abs", "Side / Oblique Exercises"])
        XCTAssertEqual(days[4].orderedExercises.map(\.name), [
            "Overhead Dumbbell Press", "Front Raises", "Rear Delt Fly", "Lateral Raises", "Shrugs", "Cardio"])
        XCTAssertTrue(days.allSatisfy { $0.assignedWeekdays.isEmpty }, "No forced weekday schedule")
    }

    func testSeedDoesNotInventPrescriptions() throws {
        let ctx = try makeContext()
        try DefaultPlanSeeder.seedIfNeeded(in: ctx)
        let all = try ctx.fetch(FetchDescriptor<TemplateExercise>())
        XCTAssertEqual(all.count, 31)
        for ex in all {
            XCTAssertNil(ex.prescribedSets); XCTAssertNil(ex.minReps); XCTAssertNil(ex.maxReps)
            XCTAssertNil(ex.startingWeight); XCTAssertNil(ex.restSeconds); XCTAssertNil(ex.weightIncrement)
            XCTAssertFalse(ex.isConfigured)
        }
        let cardio = all.filter { $0.name == "Cardio" }
        XCTAssertEqual(cardio.count, 4)
        XCTAssertTrue(cardio.allSatisfy { $0.trackingMode == .cardio })
    }

    func testSeedsOnlyOnceAndNeverOverwritesEdits() throws {
        let ctx = try makeContext()
        try DefaultPlanSeeder.seedIfNeeded(in: ctx)
        let day = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutTemplate>()).first { $0.order == 0 })
        day.name = "Pull Day"

        XCTAssertFalse(try DefaultPlanSeeder.seedIfNeeded(in: ctx))
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutProgram>()), 1)
        XCTAssertEqual(day.name, "Pull Day")
    }

    func testDeletingEverythingDoesNotReseed() throws {
        let ctx = try makeContext()
        try DefaultPlanSeeder.seedIfNeeded(in: ctx)
        for p in try ctx.fetch(FetchDescriptor<WorkoutProgram>()) { ctx.delete(p) }
        try ctx.save()
        XCTAssertFalse(try DefaultPlanSeeder.seedIfNeeded(in: ctx))
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutProgram>()), 0)
    }

    func testSequentialRotationIgnoresGaps() throws {
        let ctx = try makeContext()
        try DefaultPlanSeeder.seedIfNeeded(in: ctx)
        let program = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutProgram>()).first)
        let days = program.orderedTemplates

        XCTAssertEqual(SplitScheduler.status(for: program, sessions: []).nextInRotation?.id, days[0].id)

        let s = WorkoutSession(template: days[4])
        ctx.insert(s)
        s.completedAt = Date().addingTimeInterval(-10 * 86_400) // ten days ago – still not "missed"
        let status = SplitScheduler.status(for: program, sessions: [s])
        XCTAssertEqual(status.nextInRotation?.id, days[0].id, "Wraps from Day 5 to Day 1")
        XCTAssertFalse(status.isRestDay)
    }

    func testEditingOperations() throws {
        let ctx = try makeContext()
        try DefaultPlanSeeder.seedIfNeeded(in: ctx)
        let core = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutTemplate>()).first { $0.order == 3 })

        let plank = core.addExercise(named: "Plank", mode: .duration, primary: .abs, context: ctx)
        XCTAssertEqual(core.orderedExercises.last?.id, plank.id)

        let abs = core.orderedExercises[1]
        let copy = core.duplicate(abs, context: ctx)
        XCTAssertEqual(core.orderedExercises[2].id, copy.id)

        core.moveExercises(from: IndexSet(integer: 0), to: core.exercises.count) // Cardio to the end
        XCTAssertEqual(core.orderedExercises.last?.name, "Cardio")

        core.removeExercise(copy, context: ctx)
        XCTAssertEqual(core.orderedExercises.map(\.order), Array(0..<core.exercises.count))

        abs.acceptSuggestion()
        XCTAssertEqual(abs.prescribedSets, 3)
        XCTAssertTrue(abs.isConfigured, "Bodyweight exercises need no weight")
    }
}
