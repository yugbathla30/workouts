import SwiftUI
import SwiftData

struct WorkoutSessionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: WorkoutSession

    @State private var restEndsAt: Date?
    @State private var confirmDiscard = false
    @State private var nothingLogged = false

    private var hasCompletedSets: Bool {
        session.exerciseLogs.contains { log in log.sets.contains(where: \.isCompleted) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(session.orderedLogs) { log in
                    ExerciseLogSection(log: log) { rest in
                        if let rest, rest > 0 { restEndsAt = Date().addingTimeInterval(TimeInterval(rest)) }
                    }
                }
            }
            .navigationTitle(Calendar.current.isDateInToday(session.startedAt)
                             ? session.templateNameSnapshot
                             : "\(session.templateNameSnapshot) · \(session.startedAt.formatted(.dateTime.day().month(.abbreviated)))")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                if let end = restEndsAt, end > Date() {
                    RestTimerBanner(endsAt: end) { restEndsAt = nil }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Menu {
                        Button("Minimise") { dismiss() }
                        Button("Discard workout", role: .destructive) { confirmDiscard = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Finish") {
                        guard hasCompletedSets else { nothingLogged = true; confirmDiscard = true; return }
                        try? WorkoutSessionService.finish(session, in: context)
                        AutoBackup.runQuietly(context: context)
                        dismiss()
                    }
                    .bold()
                }
            }
            .confirmationDialog(nothingLogged
                                    ? "No sets are ticked off yet. Discard this workout?"
                                    : "Discard this workout? Nothing will be saved.",
                                isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) {
                    try? WorkoutSessionService.discard(session, in: context)
                    dismiss()
                }
                Button("Keep logging", role: .cancel) { nothingLogged = false }
            }
            .numberPadDoneButton()
        }
    }
}

private struct ExerciseLogSection: View {
    @Environment(\.modelContext) private var context
    @Bindable var log: ExerciseLog
    let onSetCompleted: (Int?) -> Void

    var body: some View {
        let ex = log.templateExercise
        Section {
            if log.skipped && log.sets.isEmpty {
                Button("Log this exercise") { WorkoutSessionService.addSet(to: log, in: context) }
            } else {
                ForEach(log.orderedSets) { set in
                    SetRow(set: set, mode: log.trackingMode) {
                        if set.isCompleted { onSetCompleted(ex?.restSeconds) }
                    }
                }
                .onDelete { offsets in
                    let ordered = log.orderedSets
                    let doomed = offsets.map { ordered[$0] }
                    let ids = Set(doomed.map(\.id))
                    log.sets.removeAll { ids.contains($0.id) }   // detach first, then delete
                    doomed.forEach { context.delete($0) }
                }
                if log.trackingMode != .cardio || log.sets.isEmpty {
                    Button { WorkoutSessionService.addSet(to: log, in: context) }
                        label: { Label("Add set", systemImage: "plus") }
                        .font(.subheadline)
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(log.exerciseNameSnapshot).font(.headline).textCase(nil)
                    if ex?.isOptional == true { Text("optional").font(.caption2) }
                }
                // Cached when the workout started, so typing in a set doesn't recompute history.
                if !log.lastSummary.isEmpty {
                    Text("Last: \(log.lastSummary)").font(.caption).textCase(nil)
                }
                if !log.coachNote.isEmpty {
                    Text(log.coachNote).font(.caption).textCase(nil)
                } else if ex?.isConfigured == false {
                    Text("Not configured – skipped unless you log it.").font(.caption).textCase(nil)
                }
            }
        }
    }
}

private struct SetRow: View {
    @Bindable var set: SetLog
    let mode: TrackingMode
    let toggled: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text("\(set.index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 16)
            switch mode {
            case .weightReps, .bodyweightReps:
                NumberBox(placeholder: mode == .weightReps ? WeightFormat.unit : "+\(WeightFormat.unit)", value: $set.weight)
                Text("×").foregroundStyle(.secondary)
                IntBox(placeholder: "reps", value: $set.reps)
                IntBox(placeholder: "RIR", value: $set.rir).frame(maxWidth: 50)
            case .duration:
                IntBox(placeholder: "sec", value: $set.durationSeconds)
                IntBox(placeholder: "reps", value: $set.reps).frame(maxWidth: 60)
            case .cardio:
                IntBox(placeholder: "min", value: Binding(
                    get: { set.durationSeconds.map { $0 / 60 } },
                    set: { set.durationSeconds = $0.map { $0 * 60 } }))
                NumberBox(placeholder: "km", value: $set.distance)
                NumberBox(placeholder: "lvl", value: $set.level)
                IntBox(placeholder: "kcal", value: $set.calories)
            }
            Spacer(minLength: 0)
            Button {
                set.isCompleted.toggle()
                toggled()
            } label: {
                Image(systemName: set.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.isCompleted ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct IntBox: View {
    let placeholder: String
    @Binding var value: Int?
    var body: some View {
        NumberField(placeholder: placeholder, value: $value)
            .multilineTextAlignment(.center)
            .textFieldStyle(.roundedBorder)
    }
}

private struct NumberBox: View {
    let placeholder: String
    @Binding var value: Double?
    var body: some View {
        NumberField(placeholder: placeholder, value: $value, decimal: true)
            .multilineTextAlignment(.center)
            .textFieldStyle(.roundedBorder)
    }
}

private struct RestTimerBanner: View {
    let endsAt: Date
    let onDone: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let remaining = max(0, Int(endsAt.timeIntervalSince(ctx.date).rounded()))
            HStack {
                Image(systemName: "timer")
                Text("Rest \(remaining / 60):\(String(format: "%02d", remaining % 60))").monospacedDigit()
                Spacer()
                Button("Skip", action: onDone)
            }
            .padding()
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal)
            .onChange(of: remaining == 0) { _, done in if done { onDone() } }
        }
    }
}
