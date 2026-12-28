import SwiftUI
import SwiftData

struct TemplateEditorView: View {
    @Environment(\.modelContext) private var context
    @Bindable var template: WorkoutTemplate
    @Query(filter: #Predicate<WorkoutSession> { $0.completedAt == nil }) private var openSessions: [WorkoutSession]

    @State private var showingAdd = false
    @State private var liveSession: WorkoutSession?
    @State private var editMode: EditMode = .inactive

    var body: some View {
        List {
            Section("Day") {
                TextField("Name", text: $template.name)
                TextField("Category (e.g. Back / Biceps)", text: $template.category)
                WeekdayPicker(selection: Binding(get: { template.weekdays },
                                                 set: { template.weekdays = $0 }))
            }

            Section {
                ForEach(template.orderedExercises) { ex in
                    NavigationLink(value: ex) { ExerciseRow(exercise: ex) }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { template.removeExercise(ex, context: context) }
                                label: { Label("Delete", systemImage: "trash") }
                            Button { template.duplicate(ex, context: context) }
                                label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                                .tint(.blue)
                        }
                        .contextMenu {
                            Button { template.duplicate(ex, context: context) }
                                label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                            Button(role: .destructive) { template.removeExercise(ex, context: context) }
                                label: { Label("Delete", systemImage: "trash") }
                        }
                }
                .onMove { template.moveExercises(from: $0, to: $1) }
                .onDelete { offsets in
                    let ordered = template.orderedExercises
                    offsets.map { ordered[$0] }.forEach { template.removeExercise($0, context: context) }
                }

                Button { showingAdd = true } label: { Label("Add exercise", systemImage: "plus") }
            } header: {
                HStack {
                    Text("Exercises")
                    Spacer()
                    Button(editMode.isEditing ? "Done" : "Reorder") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .font(.caption.bold())
                }
            } footer: {
                let pending = template.exercisesNeedingSetup
                if !pending.isEmpty {
                    Text("Set up \(pending.map(\.name).joined(separator: ", ")) before logging. Optional exercises can be left unconfigured.")
                }
            }

            Section("Notes") {
                TextField("Notes for this day", text: $template.notes, axis: .vertical)
            }

            Section {
                Button {
                    liveSession = openSessions.first ?? WorkoutSessionService.start(template, in: context)
                } label: {
                    Label(openSessions.isEmpty ? "Start \(template.name)" : "Resume open workout",
                          systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!template.isReadyToLog && openSessions.isEmpty)
                .listRowBackground(Color.clear)
            }
        }
        .environment(\.editMode, $editMode)
        .navigationTitle("Day \(template.order + 1)")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAdd) { AddExerciseSheet(template: template) }
        .fullScreenCover(item: $liveSession) { WorkoutSessionView(session: $0) }
    }
}

struct ExerciseRow: View {
    let exercise: TemplateExercise

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(exercise.name).font(.body.weight(.medium))
                if exercise.isOptional {
                    Text("Optional").font(.caption2).foregroundStyle(.secondary)
                        .padding(.horizontal, 5).background(Capsule().stroke(.secondary.opacity(0.5)))
                }
            }
            HStack(spacing: 4) {
                Text(exercise.prescriptionSummary)
                    .foregroundStyle(exercise.isConfigured ? Color.secondary : Color.orange)
                if let m = exercise.primaryMuscle { Text("· \(m.displayName)").foregroundStyle(.secondary) }
            }
            .font(.caption)
        }
    }
}

struct WeekdayPicker: View {
    @Binding var selection: [Weekday]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Weekdays (optional)").font(.caption).foregroundStyle(.secondary)
            HStack {
                ForEach(Weekday.mondayFirst) { day in
                    let on = selection.contains(day)
                    Button(String(day.shortName.prefix(2))) {
                        if on { selection.removeAll { $0 == day } } else { selection.append(day) }
                    }
                    .font(.caption.bold())
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accentColor : Color.secondary.opacity(0.12)))
                    .foregroundStyle(on ? .white : .primary)
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct AddExerciseSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let template: WorkoutTemplate

    @State private var name = ""
    @State private var mode: TrackingMode = .weightReps
    @State private var primary: MuscleGroup?

    /// Quick picks, mainly for the Cardio & Core day.
    private let quickPicks: [(String, TrackingMode, MuscleGroup)] = [
        ("Crunches", .bodyweightReps, .abs), ("Leg Raises", .bodyweightReps, .abs),
        ("Plank", .duration, .abs), ("Side Plank", .duration, .obliques),
        ("Russian Twists", .bodyweightReps, .obliques), ("Cable Woodchopper", .weightReps, .obliques),
        ("Treadmill", .cardio, .cardiovascular), ("Cycling", .cardio, .cardiovascular),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Exercise name", text: $name)
                    Picker("Tracking", selection: $mode) {
                        ForEach(TrackingMode.allCases) { Text($0.displayName).tag($0) }
                    }
                    Picker("Primary muscle", selection: $primary) {
                        Text("None").tag(MuscleGroup?.none)
                        ForEach(MuscleGroup.allCases) { Text($0.displayName).tag(Optional($0)) }
                    }
                }
                Section("Quick add") {
                    ForEach(quickPicks, id: \.0) { pick in
                        Button(pick.0) { name = pick.0; mode = pick.1; primary = pick.2 }
                    }
                }
            }
            .navigationTitle("Add Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        template.addExercise(named: name.trimmingCharacters(in: .whitespaces),
                                             mode: mode, primary: primary, context: context)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
