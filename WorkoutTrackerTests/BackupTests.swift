import XCTest
import SwiftData
@testable import WorkoutTracker

@MainActor
final class BackupTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        return ModelContext(try ModelContainer(for: WorkoutTrackerApp.schema, configurations: config))
    }

    func testRoundTripRestoresPlanHistoryAndLinks() throws {
        // Build some real data.
        let source = try makeContext()
        try DefaultPlanSeeder.seedIfNeeded(in: source)
        let day1 = try XCTUnwrap(try source.fetch(FetchDescriptor<WorkoutTemplate>()).first { $0.order == 0 })
        day1.name = "Pull Day"
        let lat = day1.orderedExercises[0]
        lat.prescribedSets = 3; lat.minReps = 8; lat.maxReps = 12; lat.startingWeight = 15; lat.weightIncrement = 2.5
        let session = WorkoutSessionService.start(day1, in: source)
        for set in session.orderedLogs[0].sets { set.reps = 12; set.rir = 2; set.isCompleted = true }
        try WorkoutSessionService.finish(session, in: source)

        let data = try BackupService.exportData(from: source)

        // Restore into a fresh install (which seeds the default plan first).
        let target = try makeContext()
        try DefaultPlanSeeder.seedIfNeeded(in: target)
        let summary = try BackupService.restore(from: data, into: target)

        XCTAssertEqual(summary.days, 5)
        XCTAssertEqual(summary.workouts, 1)
        XCTAssertEqual(try target.fetchCount(FetchDescriptor<WorkoutProgram>()), 1, "Seeded plan replaced, not duplicated")

        let restoredDay = try XCTUnwrap(try target.fetch(FetchDescriptor<WorkoutTemplate>()).first { $0.order == 0 })
        XCTAssertEqual(restoredDay.name, "Pull Day")
        let restoredLat = restoredDay.orderedExercises[0]
        XCTAssertEqual(restoredLat.startingWeight, 15)

        // History is re-linked, so progression continues exactly where it left off.
        let snap = restoredLat.snapshot(before: nil)
        XCTAssertEqual(snap.previous?.completedSets, 3)
        XCTAssertEqual(snap.recommendation.weight, 17.5)

        // Restoring again doesn't reseed or duplicate.
        XCTAssertFalse(try DefaultPlanSeeder.seedIfNeeded(in: target))
        _ = try BackupService.restore(from: data, into: target)
        XCTAssertEqual(try target.fetchCount(FetchDescriptor<WorkoutSession>()), 1)
    }

    func testRejectsNonBackupFile() throws {
        let ctx = try makeContext()
        XCTAssertThrowsError(try BackupService.restore(from: Data("hello".utf8), into: ctx))
    }
}
