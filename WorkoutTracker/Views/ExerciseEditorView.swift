import SwiftUI
import SwiftData

struct ExerciseEditorView: View {
    @Bindable var exercise: TemplateExercise
    @AppStorage("weightUnit") private var unit = "kg"

    var body: some View {
        Form {
            Section("Exercise") {
                TextField("Name", text: $exercise.name)
                Picker("Tracking", selection: Binding(get: { exercise.trackingMode },
                                                      set: { exercise.trackingMode = $0 })) {
                    ForEach(TrackingMode.allCases) { Text($0.displayName).tag($0) }
                }
                Toggle("Optional", isOn: $exercise.isOptional)
            }

            if exercise.hasSuggestion, exercise.trackingMode.usesReps {
                suggestionSection
            }

            prescriptionSection

            Section("Muscles") {
                Picker("Primary", selection: Binding(get: { exercise.primaryMuscle },
                                                     set: { exercise.primaryMuscle = $0 })) {
                    Text("None").tag(MuscleGroup?.none)
                    ForEach(MuscleGroup.allCases) { Text($0.displayName).tag(Optional($0)) }
                }
                NavigationLink {
                    SecondaryMusclePicker(selection: Binding(get: { exercise.secondaryMuscles },
                                                             set: { exercise.secondaryMuscles = $0 }),
                                          excluding: exercise.primaryMuscle)
                } label: {
                    LabeledContent("Secondary",
                                   value: exercise.secondaryMuscles.isEmpty ? "None"
                                        : exercise.secondaryMuscles.map(\.displayName).joined(separator: ", "))
                }
            }

            Section("Notes") {
                TextField("Cues, machine settings, grip…", text: $exercise.notes, axis: .vertical)
                    .lineLimit(2...6)
            }

            ExerciseProgressSection(exercise: exercise)
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .numberPadDoneButton()
    }

    // MARK: Sections

    private var suggestionSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading) {
                    Text("Suggested starting point").font(.subheadline.bold())
                    Text("\(exercise.suggestedSets ?? 0) sets × \(exercise.suggestedMinReps ?? 0)–\(exercise.suggestedMaxReps ?? 0) reps")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Use") { withAnimation { exercise.acceptSuggestion() } }
                    .buttonStyle(.bordered)
            }
        } footer: {
            Text("Only a suggestion – weights are never filled in for you.")
        }
    }

    @ViewBuilder private var prescriptionSection: some View {
        Section {
            switch exercise.trackingMode {
            case .weightReps, .bodyweightReps:
                IntField("Sets", value: $exercise.prescribedSets)
                IntField("Min reps", value: $exercise.minReps)
                IntField("Max reps", value: $exercise.maxReps)
                DoubleField(exercise.trackingMode == .weightReps ? "Starting weight (\(unit))"
                                                                  : "Added weight (\(unit), optional)",
                            value: $exercise.startingWeight)
                DoubleField("Weight increment (\(unit))", value: $exercise.weightIncrement)
                RestPicker(seconds: $exercise.restSeconds)
            case .duration:
                IntField("Sets", value: $exercise.prescribedSets)
                IntField("Target hold (seconds)", value: $exercise.targetDurationSeconds)
                IntField("Increase by (seconds)", value: $exercise.durationIncrementSeconds)
                RestPicker(seconds: $exercise.restSeconds)
            case .cardio:
                IntField("Target duration (minutes)", value: Binding(
                    get: { exercise.targetDurationSeconds.map { $0 / 60 } },
                    set: { exercise.targetDurationSeconds = $0.map { $0 * 60 } }))
                IntField("Increase by (minutes)", value: Binding(
                    get: { exercise.durationIncrementSeconds.map { $0 / 60 } },
                    set: { exercise.durationIncrementSeconds = $0.map { $0 * 60 } }))
                DoubleField("Target distance (km, optional)", value: $exercise.targetDistance)
            }
        } header: {
            Text("Prescription")
        } footer: {
            if !exercise.isConfigured {
                Text(missingHint).foregroundStyle(.orange)
            } else if let lo = exercise.minReps, let hi = exercise.maxReps, hi < lo {
                Text("Max reps must be at least min reps.").foregroundStyle(.red)
            } else if let inc = exercise.weightIncrement, let w = exercise.startingWeight, w > 0, inc > w * 0.25 {
                Text("A \(WeightFormat.string(inc)) increment is \(Int((inc / w * 100).rounded()))% of your starting weight – most lifters use 1–2.5 \(unit) for small lifts.")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var missingHint: String {
        switch exercise.trackingMode {
        case .weightReps:     return "Enter sets, a rep range and your starting weight to start logging."
        case .bodyweightReps: return "Enter sets and a rep range to start logging."
        case .duration:       return "Enter sets and a target hold time to start logging."
        case .cardio:         return "Enter a target duration to start logging."
        }
    }
}

// MARK: - Progress (history + next recommendation)

struct ExerciseProgressSection: View {
    let exercise: TemplateExercise

    var body: some View {
        let progress = exercise.progress
        Section("Progress") {
            VStack(alignment: .leading, spacing: 4) {
                Text("Next time").font(.caption).foregroundStyle(.secondary)
                Text(RecommendationText.headline(progress.recommendation, mode: exercise.trackingMode))
                    .font(.headline)
                Text(progress.recommendation.message).font(.footnote).foregroundStyle(.secondary)
            }
            if let prev = progress.previous {
                LabeledContent("Last session", value: prev.setsDescription)
                LabeledContent("Date", value: prev.date.formatted(date: .abbreviated, time: .omitted))
                if let rir = prev.averageRIR {
                    LabeledContent("Avg RIR", value: rir.formatted(.number.precision(.fractionLength(1))))
                }
            }
            if !progress.sessions.isEmpty {
                LabeledContent("Sessions logged", value: "\(progress.sessions.count)")
                LabeledContent("Completed sets", value: "\(progress.totalCompletedSets)")
                if exercise.trackingMode.usesLoad, progress.totalVolume > 0 {
                    LabeledContent("Total volume", value: WeightFormat.string(progress.totalVolume))
                }
                if let best = progress.bestEstimated1RM {
                    LabeledContent("Best est. 1RM", value: WeightFormat.string(ExerciseHistoryRounding.one(best)))
                }
                NavigationLink("Full history") { ExerciseHistoryView(exercise: exercise) }
            }
        }
    }
}

enum ExerciseHistoryRounding {
    static func one(_ x: Double) -> Double { (x * 10).rounded() / 10 }
}

enum RecommendationText {
    static func headline(_ r: Recommendation, mode: TrackingMode) -> String {
        if r.kind == .needsSetup { return "Set up this exercise" }
        switch mode {
        case .weightReps:
            return "\(r.sets ?? 0) × \(r.targetReps ?? 0) @ \(WeightFormat.string(r.weight))"
        case .bodyweightReps:
            let load = (r.weight ?? 0) > 0 ? " +\(WeightFormat.string(r.weight))" : ""
            return "\(r.sets ?? 0) × \(r.targetReps ?? 0)\(load)"
        case .duration:
            return "\(r.sets ?? 0) × \(DurationFormat.string(r.durationSeconds))"
        case .cardio:
            var s = DurationFormat.string(r.durationSeconds)
            if let d = r.distance { s += " · \(d.formatted()) km" }
            return s
        }
    }
}

// MARK: - Small inputs

struct IntField: View {
    let title: String
    @Binding var value: Int?
    init(_ title: String, value: Binding<Int?>) { self.title = title; self._value = value }

    var body: some View {
        LabeledContent(title) {
            NumberField(placeholder: "—", value: $value)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 100)
        }
    }
}

struct DoubleField: View {
    let title: String
    @Binding var value: Double?
    init(_ title: String, value: Binding<Double?>) { self.title = title; self._value = value }

    var body: some View {
        LabeledContent(title) {
            NumberField(placeholder: "—", value: $value, decimal: true)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 100)
        }
    }
}

struct RestPicker: View {
    @Binding var seconds: Int?
    private let options = [30, 45, 60, 75, 90, 120, 150, 180, 240, 300]

    var body: some View {
        Picker("Rest", selection: $seconds) {
            Text("Not set").tag(Int?.none)
            ForEach(options, id: \.self) { Text(DurationFormat.string($0)).tag(Optional($0)) }
        }
    }
}

struct SecondaryMusclePicker: View {
    @Binding var selection: [MuscleGroup]
    let excluding: MuscleGroup?

    var body: some View {
        List(MuscleGroup.allCases.filter { $0 != excluding }) { m in
            Button {
                if selection.contains(m) { selection.removeAll { $0 == m } } else { selection.append(m) }
            } label: {
                HStack {
                    Text(m.displayName).foregroundStyle(.primary)
                    Spacer()
                    if selection.contains(m) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
            }
        }
        .navigationTitle("Secondary Muscles")
    }
}
