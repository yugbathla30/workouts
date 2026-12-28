import SwiftUI
import SwiftData

@main
struct WorkoutTrackerApp: App {
    let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(for: Self.schema)
        } catch {
            fatalError("Could not open the workout database: \(error)")
        }
        // Seed synchronously before the first frame so Home and Workouts never show an empty state on first launch.
        let container = self.container
        MainActor.assumeIsolated {
            do {
                try DefaultPlanSeeder.seedIfNeeded(in: container.mainContext)
                try PlanPreset.applyIfNeeded(in: container.mainContext)   // one-time sets/reps/weights
            } catch { assertionFailure("Seeding failed: \(error)") }
        }
    }

    static let schema = Schema([
        AppState.self,
        WorkoutProgram.self, WorkoutTemplate.self, TemplateExercise.self,
        WorkoutSession.self, ExerciseLog.self, SetLog.self,
    ])

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)   // always dark, regardless of the phone's setting
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            CalendarView()
                .tabItem { Label("Calendar", systemImage: "calendar") }
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }
            WorkoutsView()
                .tabItem { Label("Workouts", systemImage: "dumbbell") }
        }
        .task { await InstallExpiry.scheduleReminder() }
        .onChange(of: scenePhase) { _, phase in
            // Leaving the app is the last chance to save a copy before iOS may suspend it.
            if phase == .background { AutoBackup.runQuietly(context: context) }
        }
    }
}
