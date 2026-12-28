import Foundation

/// Per-session summary used for history lists and charts.
struct SessionSummary: Identifiable, Equatable {
    let id: UUID
    let date: Date
    let mode: TrackingMode
    let completedSets: Int
    let weights: [Double]
    let reps: [Int]
    let rirs: [Int]
    let topWeight: Double?
    let totalReps: Int
    let averageRIR: Double?
    let volume: Double
    let estimatedOneRepMax: Double?
    let totalDurationSeconds: Int
    let totalDistance: Double

    var setsDescription: String {
        switch mode {
        case .weightReps, .bodyweightReps:
            return zip(weights, reps)
                .map { w, r in w > 0 ? "\(w.formatted())×\(r)" : "\(r)" }
                .joined(separator: ", ")
        case .duration:
            return "\(completedSets) × \(DurationFormat.string(totalDurationSeconds / max(1, completedSets)))"
        case .cardio:
            var s = DurationFormat.string(totalDurationSeconds)
            if totalDistance > 0 { s += " · \(totalDistance.formatted()) km" }
            return s
        }
    }
}

/// Everything the UI needs about one exercise slot: history, totals, last performance, next target.
struct ExerciseProgress {
    let sessions: [SessionSummary]          // newest first
    let recommendation: Recommendation

    var previous: SessionSummary? { sessions.first }
    var totalCompletedSets: Int { sessions.reduce(0) { $0 + $1.completedSets } }
    var totalVolume: Double { sessions.reduce(0) { $0 + $1.volume } }
    var heaviestWeight: Double? { sessions.compactMap(\.topWeight).max() }
    var bestEstimated1RM: Double? { sessions.compactMap(\.estimatedOneRepMax).max() }
    var weightHistory: [(Date, Double)] { sessions.reversed().compactMap { s in s.topWeight.map { (s.date, $0) } } }
    var repHistory: [(Date, Int)] { sessions.reversed().map { ($0.date, $0.totalReps) } }
    var rirHistory: [(Date, Double)] { sessions.reversed().compactMap { s in s.averageRIR.map { (s.date, $0) } } }
}

enum ExerciseHistory {

    static func summarize(_ session: PerformedSession, id: UUID = UUID(), mode: TrackingMode) -> SessionSummary {
        let sets = session.sets
        let weights = sets.map { $0.weight ?? 0 }
        let reps = sets.map { $0.reps ?? 0 }   // aligned with weights
        let rirs = sets.compactMap(\.rir)
        let volume = sets.reduce(0.0) { $0 + ($1.weight ?? 0) * Double($1.reps ?? 0) }
        // Epley e1RM, only meaningful for loaded sets up to ~12 reps.
        let e1rm = sets.compactMap { s -> Double? in
            guard let w = s.weight, w > 0, let r = s.reps, r > 0, r <= 12 else { return nil }
            return w * (1 + Double(r) / 30)
        }.max()

        return SessionSummary(
            id: id, date: session.date, mode: mode,
            completedSets: sets.count,
            weights: weights, reps: reps, rirs: rirs,
            topWeight: mode.usesLoad ? weights.max().flatMap { $0 > 0 ? $0 : nil } : nil,
            totalReps: reps.reduce(0, +),
            averageRIR: rirs.isEmpty ? nil : Double(rirs.reduce(0, +)) / Double(rirs.count),
            volume: volume,
            estimatedOneRepMax: e1rm,
            totalDurationSeconds: sets.compactMap(\.durationSeconds).reduce(0, +),
            totalDistance: sets.compactMap(\.distance).reduce(0, +)
        )
    }
}

// MARK: - SwiftData adapters

extension ExerciseLog {
    /// Completed working sets as an engine value. Returns nil for skipped/empty logs.
    var performedSession: PerformedSession? {
        guard !skipped else { return nil }
        let sets = completedWorkingSets.map {
            PerformedSet(weight: $0.weight, reps: $0.reps, rir: $0.rir,
                         durationSeconds: $0.durationSeconds, distance: $0.distance)
        }
        return sets.isEmpty ? nil : PerformedSession(date: session?.startedAt ?? date, sets: sets)
    }
}

extension TemplateExercise {
    /// Logs from completed sessions only, newest first. With `cutoff`, only sessions that started before it
    /// (used when viewing or back-filling a past date in the calendar).
    func completedLogs(before cutoff: Date?) -> [ExerciseLog] {
        logs.filter { log in
            guard let s = log.session, s.isCompleted, !log.skipped else { return false }
            if let cutoff { return s.startedAt < cutoff }
            return true
        }
        .sorted { ($0.session?.startedAt ?? $0.date) > ($1.session?.startedAt ?? $1.date) }
    }

    var completedLogs: [ExerciseLog] { completedLogs(before: nil) }

    func progress(before cutoff: Date?) -> ExerciseProgress {
        let pairs = completedLogs(before: cutoff).compactMap { log in log.performedSession.map { (log.id, $0) } }
        return ExerciseProgress(
            sessions: pairs.map { ExerciseHistory.summarize($0.1, id: $0.0, mode: trackingMode) },
            recommendation: ProgressionEngine.recommend(for: prescription, history: pairs.map(\.1))
        )
    }

    var progress: ExerciseProgress { progress(before: nil) }

    /// Lightweight view of "last time → this time". The engine only looks at the two most recent
    /// sessions, so pick those in one pass instead of sorting and summarising all history.
    func snapshot(before cutoff: Date?) -> ExerciseSnapshot {
        var top: [(date: Date, session: PerformedSession)] = []
        for log in logs {
            guard let s = log.session, s.isCompleted, !log.skipped else { continue }
            if let cutoff, s.startedAt >= cutoff { continue }
            if top.count == 2, let oldest = top.last, s.startedAt <= oldest.date { continue }
            guard let performed = log.performedSession else { continue }
            top.append((s.startedAt, performed))
            top.sort { $0.date > $1.date }
            if top.count > 2 { top.removeLast() }
        }
        let history = top.map(\.session)
        return ExerciseSnapshot(
            previous: history.first.map { ExerciseHistory.summarize($0, mode: trackingMode) },
            recommendation: ProgressionEngine.recommend(for: prescription, history: history)
        )
    }
}

struct ExerciseSnapshot {
    let previous: SessionSummary?
    let recommendation: Recommendation
}
