import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WorkoutProgram> { $0.isActive }) private var activePrograms: [WorkoutProgram]
    @Query(filter: #Predicate<WorkoutSession> { $0.completedAt == nil }) private var openSessions: [WorkoutSession]
    /// Only the 5 most recent workouts are loaded (enough for "Recent" and for picking the next day).
    @Query(HomeView.recentDescriptor) private var recent: [WorkoutSession]

    static var recentDescriptor: FetchDescriptor<WorkoutSession> {
        var d = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.completedAt != nil },
                                                sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        d.fetchLimit = 5
        return d
    }

    @State private var liveSession: WorkoutSession?

    private var program: WorkoutProgram? { activePrograms.first }
    private var inProgress: WorkoutSession? { openSessions.first }

    var body: some View {
        NavigationStack {
            List {
                if let inProgress {
                    Section {
                        Button {
                            liveSession = inProgress
                        } label: {
                            Label("Resume \(inProgress.templateNameSnapshot)", systemImage: "play.circle.fill")
                                .font(.headline)
                        }
                    }
                }

                if let program {
                    let status = SplitScheduler.status(for: program, sessions: recent)
                    Section("Up next") {
                        ForEach(upNext(status), id: \.id) { template in
                            UpNextCard(template: template, onStart: start)
                        }
                        if status.isRestDay {
                            Label("Rest day – nothing scheduled today. You can still train any day below.",
                                  systemImage: "bed.double")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }

                    Section(program.name) {
                        ForEach(program.orderedTemplates) { template in
                            NavigationLink(value: template) {
                                TemplateRow(template: template)
                            }
                        }
                    }
                } else {
                    ContentUnavailableView("No active program", systemImage: "list.bullet.clipboard",
                                           description: Text("Activate a program from the Workouts tab."))
                }

                if !recent.isEmpty {
                    Section("Recent") {
                        ForEach(recent) { s in
                            VStack(alignment: .leading) {
                                Text(s.templateNameSnapshot).font(.subheadline.bold())
                                Text((s.completedAt ?? s.startedAt).formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Home")
            .navigationDestination(for: WorkoutTemplate.self) { TemplateEditorView(template: $0) }
            .navigationDestination(for: TemplateExercise.self) { ExerciseEditorView(exercise: $0) }
            .fullScreenCover(item: $liveSession) { WorkoutSessionView(session: $0) }
        }
    }

    private func upNext(_ status: SplitScheduler.Status) -> [WorkoutTemplate] {
        if !status.scheduledToday.isEmpty { return status.scheduledToday }
        if status.isRestDay { return [] }
        return status.nextInRotation.map { [$0] } ?? []
    }

    private func start(_ template: WorkoutTemplate) {
        if let inProgress { liveSession = inProgress; return }
        liveSession = WorkoutSessionService.start(template, in: context)
    }
}

struct UpNextCard: View {
    let template: WorkoutTemplate
    let onStart: (WorkoutTemplate) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Day \(template.order + 1) · \(template.category)")
                .font(.caption).foregroundStyle(.secondary)
            Text(template.name).font(.title2.bold())
            Text(template.orderedExercises.map(\.name).joined(separator: " · "))
                .font(.footnote).foregroundStyle(.secondary).lineLimit(2)

            let pending = template.exercisesNeedingSetup.count
            if pending > 0 {
                NavigationLink(value: template) {
                    Label("\(pending) exercise\(pending == 1 ? "" : "s") need setup before logging",
                          systemImage: "slider.horizontal.3")
                }
                .font(.subheadline)
            } else {
                Button { onStart(template) } label: {
                    Label("Start workout", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 4)
    }
}

struct TemplateRow: View {
    let template: WorkoutTemplate

    var body: some View {
        HStack {
            Text("\(template.order + 1)")
                .font(.headline.monospacedDigit())
                .frame(width: 28, height: 28)
                .background(Circle().fill(.tint.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(template.name).font(.headline)
                HStack(spacing: 6) {
                    Text(template.category)
                    if !template.weekdays.isEmpty {
                        Text("· " + template.weekdays.map(\.shortName).joined(separator: ", "))
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            let pending = template.exercisesNeedingSetup.count
            if pending > 0 {
                Text("\(pending) to set up")
                    .font(.caption2.bold())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(.orange.opacity(0.2)))
            }
        }
    }
}
