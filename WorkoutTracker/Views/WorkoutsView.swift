import SwiftUI
import SwiftData

struct WorkoutsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutProgram.createdAt) private var programs: [WorkoutProgram]
    @AppStorage("weightUnit") private var weightUnit = "kg"

    private var active: WorkoutProgram? { programs.first(where: \.isActive) ?? programs.first }

    var body: some View {
        NavigationStack {
            List {
                if let program = active {
                    ProgramSection(program: program)
                }

                BackupSection()

                Section("Settings") {
                    Picker("Weight unit", selection: $weightUnit) {
                        Text("kg").tag("kg")
                        Text("lb").tag("lb")
                    }
                    if programs.count > 1 {
                        Picker("Active program", selection: Binding(
                            get: { active?.id },
                            set: { id in programs.forEach { $0.isActive = ($0.id == id) } }
                        )) {
                            ForEach(programs) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                }
            }
            .navigationTitle("Workouts")
            .navigationDestination(for: WorkoutTemplate.self) { TemplateEditorView(template: $0) }
            .navigationDestination(for: TemplateExercise.self) { ExerciseEditorView(exercise: $0) }
            .toolbar { EditButton() }
        }
    }
}

private struct ProgramSection: View {
    @Environment(\.modelContext) private var context
    @Bindable var program: WorkoutProgram

    var body: some View {
        Section {
            TextField("Program name", text: $program.name).font(.headline)
            Picker("Schedule", selection: Binding(get: { program.scheduleMode },
                                                  set: { program.scheduleMode = $0 })) {
                Text("Sequential split").tag(ScheduleMode.sequential)
                Text("Assigned weekdays").tag(ScheduleMode.weekdays)
            }
        } footer: {
            Text(program.scheduleMode == .sequential
                 ? "Days run in order whenever you train. Days off are never counted as missed."
                 : "Assign weekdays inside each day. Unassigned days are rest days, never missed workouts.")
        }

        Section("Days") {
            ForEach(program.orderedTemplates) { template in
                NavigationLink(value: template) { TemplateRow(template: template) }
                    .swipeActions(edge: .leading) {
                        Button("Duplicate") { duplicate(template) }.tint(.blue)
                    }
            }
            .onMove(perform: move)
            .onDelete(perform: delete)

            Button {
                let t = WorkoutTemplate(name: "New Day", category: "",
                                        order: program.templates.count)
                context.insert(t)
                t.program = program
            } label: { Label("Add day", systemImage: "plus") }
        }
    }

    private func move(_ offsets: IndexSet, _ dest: Int) {
        var ordered = program.orderedTemplates
        ordered.move(fromOffsets: offsets, toOffset: dest)
        for (i, t) in ordered.enumerated() { t.order = i }
    }

    private func delete(_ offsets: IndexSet) {
        let ordered = program.orderedTemplates
        let doomed = offsets.map { ordered[$0] }
        let ids = Set(doomed.map(\.id))
        program.templates.removeAll { ids.contains($0.id) }   // detach first, then delete
        doomed.forEach { context.delete($0) }
        program.normalizeTemplateOrder()
    }

    private func duplicate(_ template: WorkoutTemplate) {
        let copy = WorkoutTemplate(name: template.name + " (copy)", category: template.category,
                                   order: template.order + 1)
        for t in program.templates where t.order > template.order { t.order += 1 }
        context.insert(copy)
        copy.program = program
        for ex in template.orderedExercises {
            let c = ex.makeCopy()
            context.insert(c)
            c.template = copy
        }
    }
}
