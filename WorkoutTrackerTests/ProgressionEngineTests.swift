import XCTest
@testable import WorkoutTracker

final class ProgressionEngineTests: XCTestCase {

    private let bench = Prescription(mode: .weightReps, sets: 3, minReps: 8, maxReps: 12,
                                     startingWeight: 60, weightIncrement: 2.5)

    private func session(_ sets: [(Double, Int, Int?)], daysAgo: Double = 0) -> PerformedSession {
        PerformedSession(date: Date().addingTimeInterval(-daysAgo * 86_400),
                         sets: sets.map { PerformedSet(weight: $0.0, reps: $0.1, rir: $0.2) })
    }

    func testUnconfiguredNeedsSetup() {
        let p = Prescription(mode: .weightReps)
        XCTAssertEqual(ProgressionEngine.recommend(for: p, history: []).kind, .needsSetup)
    }

    func testFirstSessionUsesUserStartingWeight() {
        let r = ProgressionEngine.recommend(for: bench, history: [])
        XCTAssertEqual(r.kind, .firstSession)
        XCTAssertEqual(r.weight, 60)
        XCTAssertEqual(r.targetReps, 8)
    }

    func testTopOfRangeIncreasesLoad() {
        let r = ProgressionEngine.recommend(for: bench, history: [session([(60, 12, 2), (60, 12, 1), (60, 12, 1)])])
        XCTAssertEqual(r.kind, .increaseLoad)
        XCTAssertEqual(r.weight, 62.5)
        XCTAssertEqual(r.targetReps, 8)
    }

    func testHighRIRDoublesJump() {
        let r = ProgressionEngine.recommend(for: bench, history: [session([(60, 12, 4), (60, 12, 5), (60, 12, 4)])])
        XCTAssertEqual(r.weight, 65)
    }

    func testInRangeAddsReps() {
        let r = ProgressionEngine.recommend(for: bench, history: [session([(60, 10, 2), (60, 9, 1), (60, 9, 1)])])
        XCTAssertEqual(r.kind, .addReps)
        XCTAssertEqual(r.weight, 60)
        XCTAssertEqual(r.targetReps, 10)
    }

    func testTwoMissesDeload() {
        let miss1 = session([(65, 6, 0), (65, 5, 0), (65, 5, 0)], daysAgo: 7)
        let miss2 = session([(65, 6, 0), (65, 5, 0), (65, 5, 0)])   // no more reps than last time = stalled
        let r = ProgressionEngine.recommend(for: bench, history: [miss2, miss1])
        XCTAssertEqual(r.kind, .deload)
        XCTAssertEqual(r.weight, 62.5)
    }

    func testImprovingBelowFloorDoesNotDeload() {
        // Normal set-to-set fatigue (9, 8, 7) that is better than last time (8, 7, 6) must not deload.
        let p = Prescription(mode: .weightReps, sets: 3, minReps: 8, maxReps: 12, startingWeight: 10, weightIncrement: 10)
        let older = session([(10, 8, 1), (10, 7, 1), (10, 6, 1)], daysAgo: 7)
        let newer = session([(10, 9, 1), (10, 8, 1), (10, 7, 1)])
        let r = ProgressionEngine.recommend(for: p, history: [newer, older])
        XCTAssertEqual(r.kind, .repeatTarget)
        XCTAssertEqual(r.weight, 10)
    }

    func testDeloadNeverGoesToZeroWithLargeIncrement() {
        XCTAssertEqual(ProgressionEngine.deloadLoad(10, increment: 10), 9)
        XCTAssertEqual(ProgressionEngine.deloadLoad(60, increment: 2.5), 57.5)
        XCTAssertGreaterThan(ProgressionEngine.deloadLoad(0.5, increment: nil), 0)
    }

    func testSingleMissRepeats() {
        let r = ProgressionEngine.recommend(for: bench, history: [session([(65, 7, 0), (65, 6, 0), (65, 8, 1)])])
        XCTAssertEqual(r.kind, .repeatTarget)
        XCTAssertEqual(r.weight, 65)
    }

    func testCardioUsesDurationAndDistance() {
        let p = Prescription(mode: .cardio, targetDurationSeconds: 1200, durationIncrementSeconds: 120)
        let last = PerformedSession(date: Date(), sets: [PerformedSet(durationSeconds: 1200, distance: 3.1)])
        let r = ProgressionEngine.recommend(for: p, history: [last])
        XCTAssertEqual(r.kind, .cardioProgress)
        XCTAssertEqual(r.durationSeconds, 1320)
        XCTAssertEqual(r.distance, 3.1)
        XCTAssertNil(r.weight)
    }

    func testPlankProgressesDuration() {
        let p = Prescription(mode: .duration, sets: 3, targetDurationSeconds: 45, durationIncrementSeconds: 5)
        let last = PerformedSession(date: Date(), sets: Array(repeating: PerformedSet(durationSeconds: 45), count: 3))
        XCTAssertEqual(ProgressionEngine.recommend(for: p, history: [last]).durationSeconds, 50)
    }
}
