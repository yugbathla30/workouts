import XCTest
import SwiftData
@testable import WorkoutTracker

@MainActor
final class CalendarAndSessionTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        return ModelContext(try ModelContainer(for: WorkoutTrackerApp.schema, configurations: config))
    }

    func testMonthGridIsMondayFirst() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        let dec = cal.date(from: DateComponents(year: 2026, month: 12, day: 15))!
        let grid = CalendarMath.gridDays(for: dec, calendar: cal)
        XCTAssertNil(grid[0], "1 Dec 2026 is a Tuesday, so Monday is blank")
        XCTAssertNotNil(grid[1])
        XCTAssertEqual(grid.compactMap { $0 }.count, 31)
    }

    func testBackfilledWorkoutStaysOnItsDateAndFeedsProgression() throws {
        let ctx = try makeContext()
        try DefaultPlanSeeder.seedIfNeeded(in: ctx)
        let day1 = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutTemplate>()).first { $0.order == 0 })
        let lat = day1.orderedExercises[0]
        lat.prescribedSets = 3; lat.minReps = 8; lat.maxReps = 12
        lat.startingWeight = 15; lat.weightIncrement = 2.5

        let tenDaysAgo = Date().addingTimeInterval(-10 * 86_400)
        let session = WorkoutSessionService.start(day1, in: ctx, now: tenDaysAgo)
        let log = session.orderedLogs[0]
        XCTAssertEqual(log.coachNote.isEmpty, false, "Targets are cached on the log at start")
        for set in log.sets { set.reps = 12; set.isCompleted = true }
        try WorkoutSessionService.finish(session, in: ctx)

        XCTAssertEqual(session.completedAt, tenDaysAgo.addingTimeInterval(3600))
        XCTAssertNil(lat.snapshot(before: tenDaysAgo).previous, "Nothing before that date")
        let now = lat.snapshot(before: nil)
        XCTAssertEqual(now.previous?.completedSets, 3)
        XCTAssertEqual(now.recommendation.kind, .increaseLoad)
        XCTAssertEqual(now.recommendation.weight, 17.5)
    }

    func testFinishDropsUntickedSets() throws {
        let ctx = try makeContext()
        try DefaultPlanSeeder.seedIfNeeded(in: ctx)
        let day1 = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutTemplate>()).first { $0.order == 0 })
        let row = day1.orderedExercises[1]
        row.prescribedSets = 3; row.minReps = 8; row.maxReps = 12; row.startingWeight = 10

        let session = WorkoutSessionService.start(day1, in: ctx)
        let log = session.orderedLogs[1]
        log.orderedSets[0].isCompleted = true
        try WorkoutSessionService.finish(session, in: ctx)

        XCTAssertEqual(log.sets.count, 1)
        XCTAssertFalse(log.skipped)
        XCTAssertTrue(session.orderedLogs[0].skipped, "Unconfigured exercises stay skipped")
    }
}

@MainActor
final class PlanPresetTests: XCTestCase {
    func testPresetConfiguresEveryDayOnceAndKeepsLaterEdits() throws {
        let ctx = ModelContext(try ModelContainer(for: WorkoutTrackerApp.schema,
                                                  configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        try DefaultPlanSeeder.seedIfNeeded(in: ctx)
        let defaults = UserDefaults(suiteName: "PlanPresetTests-\(UUID())")!

        XCTAssertEqual(try PlanPreset.applyIfNeeded(in: ctx, defaults: defaults), 31)
        let templates = try ctx.fetch(FetchDescriptor<WorkoutTemplate>())
        XCTAssertTrue(templates.allSatisfy(\.isReadyToLog), "Every day can be started")

        let legs = try XCTUnwrap(templates.first { $0.order == 1 })
        let squat = try XCTUnwrap(legs.orderedExercises.first { $0.name == "Weighted Squat" })
        XCTAssertEqual(squat.startingWeight, 20)
        squat.startingWeight = 40                        // user edit

        XCTAssertEqual(try PlanPreset.applyIfNeeded(in: ctx, defaults: defaults), 0, "Applied only once")
        XCTAssertEqual(squat.startingWeight, 40)
    }
}
