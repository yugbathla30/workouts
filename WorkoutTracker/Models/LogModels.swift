import Foundation
import SwiftData

@Model
final class WorkoutSession {
    var id: UUID = UUID()
    var startedAt: Date = Date()
    var completedAt: Date?
    var notes: String = ""

    /// Link to the template that was performed. Snapshot fields keep history readable if it is renamed or deleted.
    var template: WorkoutTemplate?
    var templateNameSnapshot: String = ""
    var templateOrderSnapshot: Int = 0

    @Relationship(deleteRule: .cascade, inverse: \ExerciseLog.session)
    var exerciseLogs: [ExerciseLog] = []

    init(template: WorkoutTemplate) {
        self.template = template
        self.templateNameSnapshot = template.name
        self.templateOrderSnapshot = template.order
    }

    /// Used when restoring a backup (the day may no longer exist).
    init(templateName: String, templateOrder: Int) {
        self.templateNameSnapshot = templateName
        self.templateOrderSnapshot = templateOrder
    }

    var isCompleted: Bool { completedAt != nil }
    var orderedLogs: [ExerciseLog] { exerciseLogs.sorted { $0.order < $1.order } }
    var totalVolume: Double { exerciseLogs.reduce(0) { $0 + $1.totalVolume } }
}

@Model
final class ExerciseLog {
    var id: UUID = UUID()
    var order: Int = 0
    var exerciseNameSnapshot: String = ""
    var trackingModeRaw: String = TrackingMode.weightReps.rawValue
    var skipped: Bool = false
    var notes: String = ""
    var date: Date = Date()
    /// Snapshots taken when the workout starts (shown in the logging screen without recomputing history).
    var lastSummary: String = ""
    var coachNote: String = ""

    var session: WorkoutSession?
    var templateExercise: TemplateExercise?

    @Relationship(deleteRule: .cascade, inverse: \SetLog.exerciseLog)
    var sets: [SetLog] = []

    init(templateExercise: TemplateExercise, order: Int, date: Date = Date()) {
        self.templateExercise = templateExercise
        self.order = order
        self.exerciseNameSnapshot = templateExercise.name
        self.trackingModeRaw = templateExercise.trackingModeRaw
        self.date = date
    }

    /// Used when restoring a backup (the exercise may no longer exist).
    init(name: String, trackingModeRaw: String, order: Int, date: Date) {
        self.exerciseNameSnapshot = name
        self.trackingModeRaw = trackingModeRaw
        self.order = order
        self.date = date
    }

    var trackingMode: TrackingMode { TrackingMode(rawValue: trackingModeRaw) ?? .weightReps }
    var orderedSets: [SetLog] { sets.sorted { $0.index < $1.index } }
    var completedWorkingSets: [SetLog] { orderedSets.filter { $0.isCompleted && !$0.isWarmup } }
    var totalVolume: Double { completedWorkingSets.reduce(0) { $0 + $1.volume } }
}

@Model
final class SetLog {
    var id: UUID = UUID()
    var index: Int = 0
    var isWarmup: Bool = false
    var isCompleted: Bool = false

    // Strength
    var weight: Double?        // external load (added load for bodyweight moves)
    var reps: Int?
    var rir: Int?              // reps in reserve

    // Timed / cardio
    var durationSeconds: Int?
    var distance: Double?      // km
    var level: Double?         // machine level / incline / speed – free use
    var calories: Int?

    var exerciseLog: ExerciseLog?

    init(index: Int) { self.index = index }

    var volume: Double {
        guard let r = reps else { return 0 }
        return (weight ?? 0) * Double(r)
    }
}
