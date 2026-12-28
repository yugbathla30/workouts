import Foundation

// Pure value types + logic: no SwiftData, no UI. Fully unit-testable.

struct Prescription: Equatable {
    var mode: TrackingMode
    var sets: Int?
    var minReps: Int?
    var maxReps: Int?
    var startingWeight: Double?
    var weightIncrement: Double?
    var targetDurationSeconds: Int?
    var durationIncrementSeconds: Int?
    var targetDistance: Double?

    var isConfigured: Bool {
        // Cardio is a single continuous entry, so it does not need a set count.
        if mode == .cardio { return (targetDurationSeconds ?? 0) > 0 }
        guard let s = sets, s > 0 else { return false }
        switch mode {
        case .weightReps:
            guard let lo = minReps, let hi = maxReps, lo > 0, hi >= lo else { return false }
            return startingWeight != nil
        case .bodyweightReps:
            guard let lo = minReps, let hi = maxReps, lo > 0, hi >= lo else { return false }
            return true
        case .duration, .cardio:
            return (targetDurationSeconds ?? 0) > 0
        }
    }
}

struct PerformedSet: Equatable {
    var weight: Double?
    var reps: Int?
    var rir: Int?
    var durationSeconds: Int?
    var distance: Double?
}

/// One past performance of an exercise: completed, non-warm-up sets only.
struct PerformedSession: Equatable {
    var date: Date
    var sets: [PerformedSet]
}

struct Recommendation: Equatable {
    enum Kind: String, Equatable {
        case needsSetup, firstSession, increaseLoad, addReps, repeatTarget, deload,
             topOfRangeNoIncrement, increaseDuration, holdDuration, cardioMatch, cardioProgress
    }
    var kind: Kind
    var sets: Int?
    var weight: Double?
    var targetReps: Int?
    var repRange: ClosedRange<Int>?
    var durationSeconds: Int?
    var distance: Double?
    var message: String
}

enum ProgressionEngine {

    /// - Parameter history: newest first.
    static func recommend(for p: Prescription, history: [PerformedSession]) -> Recommendation {
        guard p.isConfigured else {
            return Recommendation(kind: .needsSetup, message: "Set sets, reps and starting values to get recommendations.")
        }
        let nonEmpty = history.filter { !$0.sets.isEmpty }
        switch p.mode {
        case .weightReps, .bodyweightReps: return strength(p, nonEmpty)
        case .duration:                    return timed(p, nonEmpty)
        case .cardio:                      return cardio(p, nonEmpty)
        }
    }

    // MARK: Strength – double progression with RIR awareness

    private enum Outcome { case hitTop, inRange, missed }

    private static func outcome(_ s: PerformedSession, p: Prescription, load: Double) -> Outcome {
        let lo = p.minReps!, hi = p.maxReps!, target = p.sets!
        let atLoad = s.sets.filter { ($0.weight ?? 0) == load && $0.reps != nil }
        let reps = atLoad.compactMap(\.reps)
        guard reps.count >= target else { return .missed }
        let working = Array(reps.prefix(target))
        if working.allSatisfy({ $0 >= hi }) { return .hitTop }
        if working.allSatisfy({ $0 >= lo }) { return .inRange }
        return .missed
    }

    /// Heaviest load used in the session (added load for bodyweight moves; 0 if none).
    private static func workingLoad(_ s: PerformedSession) -> Double {
        s.sets.compactMap(\.weight).max() ?? 0
    }

    private static func strength(_ p: Prescription, _ history: [PerformedSession]) -> Recommendation {
        let lo = p.minReps!, hi = p.maxReps!, sets = p.sets!
        let range = lo...hi
        let inc = (p.weightIncrement ?? 0) > 0 ? p.weightIncrement! : nil

        guard let last = history.first else {
            // Bodyweight moves start with 0 added load unless the user set one.
            let start: Double? = p.mode == .weightReps ? p.startingWeight : Optional(p.startingWeight ?? 0)
            return Recommendation(kind: .firstSession, sets: sets, weight: start, targetReps: lo,
                                  repRange: range,
                                  message: "First session: \(sets) sets of \(lo)–\(hi) reps.")
        }

        let load = workingLoad(last)
        let rirs = last.sets.compactMap(\.rir)
        let avgRIR = rirs.isEmpty ? nil : Double(rirs.reduce(0, +)) / Double(rirs.count)

        switch outcome(last, p: p, load: load) {
        case .hitTop:
            guard let inc else {
                let msg = p.mode == .bodyweightReps
                    ? "All sets at \(hi) reps. Add a weight increment to progress with load, or raise the rep range."
                    : "All sets at \(hi) reps. Set a weight increment to enable load progression."
                return Recommendation(kind: .topOfRangeNoIncrement, sets: sets, weight: load, targetReps: hi,
                                      repRange: range, message: msg)
            }
            // Lots left in the tank → bigger jump.
            let step = (avgRIR ?? 0) >= 4 ? inc * 2 : inc
            let next = load + step
            var msg = "Hit \(hi) reps on all sets – increase load by \(fmt(step)) and work back up from \(lo)."
            if load > 0, step > load * 0.25 {
                msg += " Heads-up: that's a \(Int((step / load * 100).rounded()))% jump – consider a smaller increment."
            }
            return Recommendation(kind: .increaseLoad, sets: sets, weight: next, targetReps: lo, repRange: range,
                                  message: msg)

        case .inRange:
            let minDone = last.sets.filter { ($0.weight ?? 0) == load }.compactMap(\.reps).prefix(sets).min() ?? lo
            // RIR 0 on every set → hold reps rather than chase another one.
            let allToFailure = !rirs.isEmpty && rirs.allSatisfy { $0 == 0 }
            let target = allToFailure ? max(lo, minDone) : min(hi, minDone + 1)
            return Recommendation(kind: .addReps, sets: sets, weight: load, targetReps: target, repRange: range,
                                  message: allToFailure
                                    ? "Same load – sets were to failure, aim to match \(target) reps with cleaner form."
                                    : "Same load – aim for \(target)+ reps on every set.")

        case .missed:
            let prev = history.count >= 2 ? history[1] : nil
            let sameLoadBefore = prev.map { workingLoad($0) == load } ?? false
            let improving = sameLoadBefore && totalReps(last, at: load) > totalReps(prev!, at: load)
            // Deload only when stalled: below the floor twice in a row at this load AND no more reps than last time.
            if let prev, sameLoadBefore, load > 0, !improving,
               outcome(prev, p: p, load: load) == .missed {
                let reduced = deloadLoad(load, increment: inc)
                return Recommendation(kind: .deload, sets: sets, weight: reduced, targetReps: lo, repRange: range,
                                      message: "Stalled below \(lo) reps at \(fmt(load)) – drop to \(fmt(reduced)) and rebuild.")
            }
            return Recommendation(kind: .repeatTarget, sets: sets, weight: load, targetReps: lo, repRange: range,
                                  message: improving
                                    ? "Reps are climbing at \(fmt(load)) – stay here until all \(sets) sets reach \(lo)."
                                    : "Repeat \(fmt(load)) and reach \(lo) reps on all \(sets) sets.")
        }
    }

    private static func totalReps(_ s: PerformedSession, at load: Double) -> Int {
        s.sets.filter { ($0.weight ?? 0) == load }.compactMap(\.reps).reduce(0, +)
    }

    /// One increment down, but never more than ~10% when the increment is large relative to the load, and never to zero.
    static func deloadLoad(_ load: Double, increment: Double?) -> Double {
        if let inc = increment, inc <= load * 0.2 { return load - inc }
        return max(0.5, roundToHalf(load * 0.9))
    }

    // MARK: Timed

    private static func timed(_ p: Prescription, _ history: [PerformedSession]) -> Recommendation {
        let sets = p.sets!, target = p.targetDurationSeconds!
        guard let last = history.first else {
            return Recommendation(kind: .firstSession, sets: sets, durationSeconds: target,
                                  message: "First session: \(sets) × \(DurationFormat.string(target)).")
        }
        let durations = last.sets.compactMap(\.durationSeconds)
        let shortest = durations.min() ?? 0
        let completedAll = durations.count >= sets && shortest >= target
        if completedAll {
            if let inc = p.durationIncrementSeconds, inc > 0 {
                let next = shortest + inc
                return Recommendation(kind: .increaseDuration, sets: sets, durationSeconds: next,
                                      message: "All sets held – go for \(DurationFormat.string(next)).")
            }
            return Recommendation(kind: .holdDuration, sets: sets, durationSeconds: shortest,
                                  message: "All sets held. Set a duration increment to progress automatically.")
        }
        return Recommendation(kind: .holdDuration, sets: sets, durationSeconds: max(target, shortest),
                              message: "Hold \(DurationFormat.string(max(target, shortest))) on all \(sets) sets.")
    }

    // MARK: Cardio

    private static func cardio(_ p: Prescription, _ history: [PerformedSession]) -> Recommendation {
        let target = p.targetDurationSeconds!
        guard let last = history.first else {
            return Recommendation(kind: .firstSession, sets: 1, durationSeconds: target, distance: p.targetDistance,
                                  message: "First session: \(DurationFormat.string(target))"
                                    + (p.targetDistance.map { ", \($0.formatted()) km" } ?? "") + ".")
        }
        let totalDuration = last.sets.compactMap(\.durationSeconds).reduce(0, +)
        let totalDistance = last.sets.compactMap(\.distance).reduce(0, +)
        let lastDistance: Double? = totalDistance > 0 ? totalDistance : nil

        if totalDuration >= target, let inc = p.durationIncrementSeconds, inc > 0 {
            let next = totalDuration + inc
            return Recommendation(kind: .cardioProgress, sets: 1, durationSeconds: next,
                                  distance: lastDistance ?? p.targetDistance,
                                  message: "Target met – extend to \(DurationFormat.string(next)).")
        }
        let duration = max(target, totalDuration)
        var msg = "Match \(DurationFormat.string(duration))"
        if let d = lastDistance { msg += " and beat \(d.formatted()) km" }
        return Recommendation(kind: .cardioMatch, sets: 1, durationSeconds: duration,
                              distance: lastDistance ?? p.targetDistance, message: msg + ".")
    }

    // MARK: Utils

    static func roundToHalf(_ x: Double) -> Double { (x * 2).rounded() / 2 }
    private static func fmt(_ w: Double) -> String { w.formatted(.number.precision(.fractionLength(0...2))) }
}
