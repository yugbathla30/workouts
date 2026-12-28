import Foundation
import SwiftData

// MARK: - File format (plain JSON, readable and future-proof)

struct BackupFile: Codable {
    static let currentVersion = 1
    var formatVersion = BackupFile.currentVersion
    var exportedAt = Date()
    var programs: [ProgramDTO]
    var sessions: [SessionDTO]

    struct ProgramDTO: Codable {
        var id: UUID, name: String, isActive: Bool, createdAt: Date, isDefaultSeed: Bool, scheduleModeRaw: String
        var templates: [TemplateDTO]
    }
    struct TemplateDTO: Codable {
        var id: UUID, name: String, category: String, order: Int, assignedWeekdays: [Int], notes: String, createdAt: Date
        var exercises: [ExerciseDTO]
    }
    struct ExerciseDTO: Codable {
        var id: UUID, name: String, order: Int, trackingModeRaw: String
        var primaryMuscleRaw: String?, secondaryMusclesRaw: [String]
        var prescribedSets: Int?, minReps: Int?, maxReps: Int?, startingWeight: Double?, restSeconds: Int?
        var weightIncrement: Double?, targetDurationSeconds: Int?, durationIncrementSeconds: Int?, targetDistance: Double?
        var suggestedSets: Int?, suggestedMinReps: Int?, suggestedMaxReps: Int?
        var notes: String, isOptional: Bool, createdAt: Date
    }
    struct SessionDTO: Codable {
        var id: UUID, startedAt: Date, completedAt: Date?, notes: String
        var templateID: UUID?, templateNameSnapshot: String, templateOrderSnapshot: Int
        var logs: [LogDTO]
    }
    struct LogDTO: Codable {
        var id: UUID, order: Int, exerciseNameSnapshot: String, trackingModeRaw: String, skipped: Bool
        var notes: String, date: Date, lastSummary: String, coachNote: String, templateExerciseID: UUID?
        var sets: [SetDTO]
    }
    struct SetDTO: Codable {
        var id: UUID, index: Int, isWarmup: Bool, isCompleted: Bool
        var weight: Double?, reps: Int?, rir: Int?, durationSeconds: Int?, distance: Double?, level: Double?, calories: Int?
    }
}

enum BackupError: LocalizedError {
    case newerFormat, unreadable
    var errorDescription: String? {
        switch self {
        case .newerFormat: return "This backup was made by a newer version of the app."
        case .unreadable:  return "This file isn't a Workouts backup."
        }
    }
}

// MARK: - Export / restore

enum BackupService {

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    @MainActor
    static func exportData(from context: ModelContext) throws -> Data {
        let programs = try context.fetch(FetchDescriptor<WorkoutProgram>(sortBy: [SortDescriptor(\.createdAt)]))
        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>(sortBy: [SortDescriptor(\.startedAt)]))
        let file = BackupFile(programs: programs.map(dto(program:)), sessions: sessions.map(dto(session:)))
        return try encoder.encode(file)
    }

    // Small explicit converters keep the compiler's type-checking fast.
    private static func dto(program p: WorkoutProgram) -> BackupFile.ProgramDTO {
        BackupFile.ProgramDTO(id: p.id, name: p.name, isActive: p.isActive, createdAt: p.createdAt,
                              isDefaultSeed: p.isDefaultSeed, scheduleModeRaw: p.scheduleModeRaw,
                              templates: p.orderedTemplates.map(dto(template:)))
    }

    private static func dto(template t: WorkoutTemplate) -> BackupFile.TemplateDTO {
        BackupFile.TemplateDTO(id: t.id, name: t.name, category: t.category, order: t.order,
                               assignedWeekdays: t.assignedWeekdays, notes: t.notes, createdAt: t.createdAt,
                               exercises: t.orderedExercises.map(dto(exercise:)))
    }

    private static func dto(exercise e: TemplateExercise) -> BackupFile.ExerciseDTO {
        BackupFile.ExerciseDTO(id: e.id, name: e.name, order: e.order, trackingModeRaw: e.trackingModeRaw,
                               primaryMuscleRaw: e.primaryMuscleRaw, secondaryMusclesRaw: e.secondaryMusclesRaw,
                               prescribedSets: e.prescribedSets, minReps: e.minReps, maxReps: e.maxReps,
                               startingWeight: e.startingWeight, restSeconds: e.restSeconds,
                               weightIncrement: e.weightIncrement, targetDurationSeconds: e.targetDurationSeconds,
                               durationIncrementSeconds: e.durationIncrementSeconds, targetDistance: e.targetDistance,
                               suggestedSets: e.suggestedSets, suggestedMinReps: e.suggestedMinReps,
                               suggestedMaxReps: e.suggestedMaxReps, notes: e.notes,
                               isOptional: e.isOptional, createdAt: e.createdAt)
    }

    private static func dto(session s: WorkoutSession) -> BackupFile.SessionDTO {
        BackupFile.SessionDTO(id: s.id, startedAt: s.startedAt, completedAt: s.completedAt, notes: s.notes,
                              templateID: s.template?.id, templateNameSnapshot: s.templateNameSnapshot,
                              templateOrderSnapshot: s.templateOrderSnapshot,
                              logs: s.orderedLogs.map(dto(log:)))
    }

    private static func dto(log l: ExerciseLog) -> BackupFile.LogDTO {
        BackupFile.LogDTO(id: l.id, order: l.order, exerciseNameSnapshot: l.exerciseNameSnapshot,
                          trackingModeRaw: l.trackingModeRaw, skipped: l.skipped, notes: l.notes, date: l.date,
                          lastSummary: l.lastSummary, coachNote: l.coachNote,
                          templateExerciseID: l.templateExercise?.id,
                          sets: l.orderedSets.map(dto(set:)))
    }

    private static func dto(set st: SetLog) -> BackupFile.SetDTO {
        BackupFile.SetDTO(id: st.id, index: st.index, isWarmup: st.isWarmup, isCompleted: st.isCompleted,
                          weight: st.weight, reps: st.reps, rir: st.rir,
                          durationSeconds: st.durationSeconds, distance: st.distance,
                          level: st.level, calories: st.calories)
    }

    struct RestoreSummary { let days: Int; let workouts: Int }

    /// Replaces everything in the app with the backup's contents.
    @MainActor
    static func restore(from data: Data, into context: ModelContext) throws -> RestoreSummary {
        let file: BackupFile
        do { file = try decoder.decode(BackupFile.self, from: data) } catch { throw BackupError.unreadable }
        guard file.formatVersion <= BackupFile.currentVersion else { throw BackupError.newerFormat }

        // Wipe (one by one so cascade rules remove exercises, logs and sets too).
        try context.fetch(FetchDescriptor<WorkoutSession>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<WorkoutProgram>()).forEach { context.delete($0) }
        try context.save()

        var templatesByID: [UUID: WorkoutTemplate] = [:]
        var exercisesByID: [UUID: TemplateExercise] = [:]
        var dayCount = 0

        for p in file.programs {
            let program = WorkoutProgram(name: p.name, isActive: p.isActive, isDefaultSeed: p.isDefaultSeed)
            program.id = p.id
            program.createdAt = p.createdAt
            program.scheduleModeRaw = p.scheduleModeRaw
            context.insert(program)

            for t in p.templates {
                let template = WorkoutTemplate(name: t.name, category: t.category, order: t.order)
                template.id = t.id
                template.assignedWeekdays = t.assignedWeekdays
                template.notes = t.notes
                template.createdAt = t.createdAt
                context.insert(template)
                template.program = program
                templatesByID[t.id] = template
                dayCount += 1

                for e in t.exercises {
                    let ex = TemplateExercise(name: e.name, order: e.order,
                                              trackingMode: TrackingMode(rawValue: e.trackingModeRaw) ?? .weightReps)
                    ex.id = e.id
                    ex.trackingModeRaw = e.trackingModeRaw
                    ex.primaryMuscleRaw = e.primaryMuscleRaw
                    ex.secondaryMusclesRaw = e.secondaryMusclesRaw
                    ex.prescribedSets = e.prescribedSets
                    ex.minReps = e.minReps
                    ex.maxReps = e.maxReps
                    ex.startingWeight = e.startingWeight
                    ex.restSeconds = e.restSeconds
                    ex.weightIncrement = e.weightIncrement
                    ex.targetDurationSeconds = e.targetDurationSeconds
                    ex.durationIncrementSeconds = e.durationIncrementSeconds
                    ex.targetDistance = e.targetDistance
                    ex.suggestedSets = e.suggestedSets
                    ex.suggestedMinReps = e.suggestedMinReps
                    ex.suggestedMaxReps = e.suggestedMaxReps
                    ex.notes = e.notes
                    ex.isOptional = e.isOptional
                    ex.createdAt = e.createdAt
                    context.insert(ex)
                    ex.template = template
                    exercisesByID[e.id] = ex
                }
            }
        }

        for s in file.sessions {
            let session = WorkoutSession(templateName: s.templateNameSnapshot, templateOrder: s.templateOrderSnapshot)
            session.id = s.id
            session.startedAt = s.startedAt
            session.completedAt = s.completedAt
            session.notes = s.notes
            context.insert(session)
            session.template = s.templateID.flatMap { templatesByID[$0] }

            for l in s.logs {
                let log = ExerciseLog(name: l.exerciseNameSnapshot, trackingModeRaw: l.trackingModeRaw,
                                      order: l.order, date: l.date)
                log.id = l.id
                log.skipped = l.skipped
                log.notes = l.notes
                log.lastSummary = l.lastSummary
                log.coachNote = l.coachNote
                context.insert(log)
                log.session = session
                log.templateExercise = l.templateExerciseID.flatMap { exercisesByID[$0] }

                for st in l.sets {
                    let set = SetLog(index: st.index)
                    set.id = st.id
                    set.isWarmup = st.isWarmup
                    set.isCompleted = st.isCompleted
                    set.weight = st.weight
                    set.reps = st.reps
                    set.rir = st.rir
                    set.durationSeconds = st.durationSeconds
                    set.distance = st.distance
                    set.level = st.level
                    set.calories = st.calories
                    context.insert(set)
                    set.exerciseLog = log
                }
            }
        }

        // Make sure the default plan is never seeded on top of restored data.
        if let state = try context.fetch(FetchDescriptor<AppState>()).first, state.seededPlanVersion == 0 {
            state.seededPlanVersion = DefaultPlan.version
        }
        try context.save()
        return RestoreSummary(days: dayCount, workouts: file.sessions.filter { $0.completedAt != nil }.count)
    }
}

// MARK: - Automatic backup to a folder the user picks (e.g. iCloud Drive › Workouts)

enum AutoBackup {
    private static let bookmarkKey = "autoBackupFolderBookmark"
    private static let lastBackupKey = "lastAutoBackupAt"
    static let latestFileName = "Workouts Backup.json"

    static var lastBackupAt: Date? {
        let t = UserDefaults.standard.double(forKey: lastBackupKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static var folderName: String? { resolveFolder()?.lastPathComponent }

    static func setFolder(_ url: URL) throws {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData()
        UserDefaults.standard.set(data, forKey: bookmarkKey)
    }

    static func clearFolder() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
    }

    private static func resolveFolder() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return nil }
        if stale, let fresh = try? url.bookmarkData() { UserDefaults.standard.set(fresh, forKey: bookmarkKey) }
        return url
    }

    /// Writes "Workouts Backup.json" (latest) plus one dated copy per day into the chosen folder.
    /// Returns false (and does nothing) if no folder has been chosen.
    @MainActor @discardableResult
    static func run(context: ModelContext) throws -> Bool {
        guard let folder = resolveFolder() else { return false }
        let data = try BackupService.exportData(from: context)
        let ok = folder.startAccessingSecurityScopedResource()
        defer { if ok { folder.stopAccessingSecurityScopedResource() } }

        let day = Date().formatted(.iso8601.year().month().day())
        let targets = [folder.appendingPathComponent(latestFileName),
                       folder.appendingPathComponent("Workouts Backup \(day).json")]
        var coordError: NSError?
        var writeError: Error?
        for target in targets {
            NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordError) { url in
                do { try data.write(to: url, options: .atomic) } catch { writeError = error }
            }
            if let coordError { throw coordError }
            if let writeError { throw writeError }
        }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastBackupKey)
        return true
    }

    /// Fire-and-forget version for lifecycle hooks; failures are ignored (the next run retries).
    @MainActor
    static func runQuietly(context: ModelContext) {
        _ = try? run(context: context)
    }
}
