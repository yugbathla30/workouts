import Foundation
import SwiftData

/// Creates and completes logged workouts from a template. Every exercise in the template –
/// including the seeded ones – is wired into history + progression through `ExerciseLog.templateExercise`.
enum WorkoutSessionService {

    /// Starts a session with one log per exercise, pre-filled with the engine's recommendation.
    /// Unconfigured optional exercises are included but marked skipped.
    @MainActor
    static func start(_ template: WorkoutTemplate, in context: ModelContext, now: Date = Date()) -> WorkoutSession {
        let session = WorkoutSession(template: template)
        session.startedAt = now
        context.insert(session)

        for (i, ex) in template.orderedExercises.enumerated() {
            let log = ExerciseLog(templateExercise: ex, order: i, date: now)
            context.insert(log)
            log.session = session

            guard ex.isConfigured else { log.skipped = true; continue }

            // Recommendation as of the session date, so back-filled past workouts use only earlier history.
            let snap = ex.snapshot(before: now)
            let rec = snap.recommendation
            log.lastSummary = snap.previous.map {
                "\($0.setsDescription) · \($0.date.formatted(.dateTime.day().month(.abbreviated)))"
            } ?? ""
            log.coachNote = rec.message
            let setCount = ex.trackingMode == .cardio ? 1 : (rec.sets ?? ex.prescribedSets ?? 1)
            for s in 0..<setCount {
                let set = SetLog(index: s)
                switch ex.trackingMode {
                case .weightReps, .bodyweightReps:
                    set.weight = rec.weight
                    set.reps = rec.targetReps
                case .duration:
                    set.durationSeconds = rec.durationSeconds
                case .cardio:
                    set.durationSeconds = rec.durationSeconds
                    set.distance = rec.distance
                }
                context.insert(set)
                set.exerciseLog = log
            }
        }
        return session
    }

    @MainActor
    static func finish(_ session: WorkoutSession, in context: ModelContext, now: Date = Date()) throws {
        // Drop sets that were never ticked off so they don't pollute history.
        for log in session.exerciseLogs {
            let unfinished = log.sets.filter { !$0.isCompleted }
            let anyCompleted = unfinished.count < log.sets.count
            log.sets.removeAll { !$0.isCompleted }          // detach first, then delete
            unfinished.forEach { context.delete($0) }
            if !anyCompleted { log.skipped = true }
        }
        // A session finished within 12h of starting ends now (covers workouts that run past midnight);
        // a back-filled past date is stamped on that date so history stays in order.
        let elapsed = now.timeIntervalSince(session.startedAt)
        session.completedAt = (elapsed >= 0 && elapsed < 12 * 3600) ? now : session.startedAt.addingTimeInterval(3600)
        try context.save()
    }

    @MainActor
    static func discard(_ session: WorkoutSession, in context: ModelContext) throws {
        context.delete(session)
        try context.save()
    }

    @MainActor
    static func addSet(to log: ExerciseLog, in context: ModelContext) {
        let last = log.orderedSets.last
        let set = SetLog(index: (last?.index ?? -1) + 1)
        set.weight = last?.weight
        set.reps = last?.reps
        set.durationSeconds = last?.durationSeconds
        context.insert(set)
        set.exerciseLog = log
        log.skipped = false
    }
}
