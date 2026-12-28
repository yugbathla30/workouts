import SwiftUI
import SwiftData

/// Pick a date → see what you did that day, or choose which split day you're doing and see
/// "last time" vs "this time" for every exercise before starting.
struct CalendarView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WorkoutProgram> { $0.isActive }) private var activePrograms: [WorkoutProgram]
    /// Only the open workout is observed here; month markers and day details fetch just the dates they show.
    @Query(filter: #Predicate<WorkoutSession> { $0.completedAt == nil }) private var openSessions: [WorkoutSession]

    @State private var selectedDate = Calendar.current.startOfDay(for: .now)
    @State private var month = CalendarMath.startOfMonth(.now)
    @State private var chosenTemplateID: UUID?
    @State private var liveSession: WorkoutSession?

    private let cal = Calendar.current
    private var program: WorkoutProgram? { activePrograms.first }
    private var templates: [WorkoutTemplate] { program?.orderedTemplates ?? [] }
    private var openSession: WorkoutSession? { openSessions.first }

    /// Completed workouts on the selected date (small, date-bounded fetch).
    private var daySessions: [WorkoutSession] {
        let start = cal.startOfDay(for: selectedDate)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        let d = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.startedAt >= start && $0.startedAt < end && $0.completedAt != nil },
            sortBy: [SortDescriptor(\.startedAt)])
        return (try? context.fetch(d)) ?? []
    }

    /// Most recent completed workout before `date` (fetchLimit 1 – no full-history load).
    private func lastCompleted(before date: Date) -> WorkoutSession? {
        var d = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.startedAt < date && $0.completedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    var body: some View {
        NavigationStack {
            List {
                if InstallExpiry.shouldWarn {
                    Section {
                        Label(InstallExpiry.warningText, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline).foregroundStyle(.orange)
                    }
                }
                Section {
                    MonthGridLoader(month: $month, selected: $selectedDate)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }

                // Work out the day's data once per render (each was previously re-fetched 3–4 times).
                let done = daySessions
                let suggested = suggestedTemplate
                ForEach(done) { session in
                    CompletedSessionSection(session: session)
                }

                if let template = resolvedTemplate(suggested) {
                    Section {
                        DayChooser(templates: templates, upNextID: suggested?.id,
                                   selection: Binding(get: { template.id },
                                                      set: { chosenTemplateID = $0 }))
                            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    } header: {
                        Text(done.isEmpty ? "Workout for \(dayTitle)" : "Another workout on \(dayTitle)?")
                    } footer: {
                        if let reason = suggestionReason(suggested) { Text(reason) }
                    }

                    Section {
                        ForEach(template.orderedExercises) { ex in
                            NavigationLink(value: ex) {
                                ExercisePreviewRow(exercise: ex, asOf: cutoff)
                            }
                        }
                    } header: {
                        HStack {
                            Text("\(template.name) · last time → this time")
                            Spacer()
                            NavigationLink("Edit day", value: template).font(.caption.bold()).textCase(nil)
                        }
                    }

                    Section { startButton(for: template) }
                        .listRowBackground(Color.clear)
                } else {
                    ContentUnavailableView("No active program", systemImage: "calendar.badge.exclamationmark")
                }
            }
            .navigationTitle("Calendar")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Today") {
                        selectedDate = cal.startOfDay(for: .now)
                        month = CalendarMath.startOfMonth(.now)
                    }
                }
            }
            .navigationDestination(for: WorkoutTemplate.self) { TemplateEditorView(template: $0) }
            .navigationDestination(for: TemplateExercise.self) { ExerciseEditorView(exercise: $0) }
            .fullScreenCover(item: $liveSession) { WorkoutSessionView(session: $0) }
            .onChange(of: selectedDate) { _, _ in chosenTemplateID = nil }
        }
    }

    // MARK: Derived state

    private var isToday: Bool { cal.isDateInToday(selectedDate) }
    private var isFuture: Bool { selectedDate > cal.startOfDay(for: .now) }

    /// History is evaluated as of the selected day (so back-filling a past date uses what came before it).
    private var cutoff: Date? {
        isToday || isFuture ? nil : selectedDate
    }

    private var dayTitle: String {
        if isToday { return "today" }
        if cal.isDateInYesterday(selectedDate) { return "yesterday" }
        if cal.isDateInTomorrow(selectedDate) { return "tomorrow" }
        return selectedDate.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    /// Weekday assignment wins if used; otherwise the next day in the rotation as of the selected date.
    private var suggestedTemplate: WorkoutTemplate? {
        guard let program else { return nil }
        if program.scheduleMode == .weekdays {
            let wd = cal.component(.weekday, from: selectedDate)
            if let t = templates.first(where: { $0.assignedWeekdays.contains(wd) }) { return t }
        }
        let last = lastCompleted(before: isToday || isFuture ? .distantFuture : selectedDate)
        return SplitScheduler.nextTemplate(after: last?.template, in: templates)
    }

    private func suggestionReason(_ suggested: WorkoutTemplate?) -> String? {
        guard let s = suggested else { return nil }
        if program?.scheduleMode == .weekdays,
           s.assignedWeekdays.contains(cal.component(.weekday, from: selectedDate)) {
            return "Day \(s.order + 1) is assigned to this weekday. Pick any other day if you like."
        }
        return "Day \(s.order + 1) is next in your rotation. Pick any other day if you like."
    }

    private func resolvedTemplate(_ suggested: WorkoutTemplate?) -> WorkoutTemplate? {
        if let id = chosenTemplateID, let t = templates.first(where: { $0.id == id }) { return t }
        return suggested ?? templates.first
    }


    // MARK: Start / log

    @ViewBuilder private func startButton(for template: WorkoutTemplate) -> some View {
        if let open = openSession {
            Button { liveSession = open } label: {
                Label("Resume \(open.templateNameSnapshot)", systemImage: "play.circle.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        } else if isFuture {
            Label("You can start this on the day", systemImage: "clock")
                .frame(maxWidth: .infinity).foregroundStyle(.secondary)
        } else if !template.isReadyToLog {
            NavigationLink(value: template) {
                Label("Set up \(template.exercisesNeedingSetup.count) exercise(s) first", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        } else {
            Button {
                let when = isToday ? Date() : (cal.date(bySettingHour: 12, minute: 0, second: 0, of: selectedDate) ?? selectedDate)
                liveSession = WorkoutSessionService.start(template, in: context, now: when)
            } label: {
                Label(isToday ? "Start \(template.name)" : "Log \(template.name) for \(dayTitle)",
                      systemImage: isToday ? "play.fill" : "square.and.pencil")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

// MARK: - Exercise preview: last time vs this time

private struct ExercisePreviewRow: View {
    let exercise: TemplateExercise
    let asOf: Date?

    var body: some View {
        let progress = exercise.snapshot(before: asOf)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(exercise.name).font(.body.weight(.semibold))
                if exercise.isOptional { Text("optional").font(.caption2).foregroundStyle(.secondary) }
            }
            if !exercise.isConfigured {
                Label("Needs setup – tap to add sets, reps and weight", systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.orange)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    column(title: "Last time",
                           value: progress.previous?.setsDescription ?? "First time",
                           detail: progress.previous.map { $0.date.formatted(.dateTime.day().month(.abbreviated)) },
                           tint: .secondary)
                    Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary).padding(.top, 14)
                    column(title: "This time",
                           value: RecommendationText.headline(progress.recommendation, mode: exercise.trackingMode),
                           detail: nil, tint: .accentColor)
                }
                Text(progress.recommendation.message)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func column(title: String, value: String, detail: String?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(.caption2.bold()).foregroundStyle(.secondary)
            Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(tint)
            if let detail { Text(detail).font(.caption2).foregroundStyle(.tertiary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - What was done on a date

private struct CompletedSessionSection: View {
    let session: WorkoutSession

    var body: some View {
        Section {
            ForEach(session.orderedLogs.filter { !$0.skipped }) { log in
                if let performed = log.performedSession {
                    let summary = ExerciseHistory.summarize(performed, mode: log.trackingMode)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(log.exerciseNameSnapshot).font(.subheadline.weight(.medium))
                        Text(summary.setsDescription).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            HStack {
                Circle().fill(DayColor.color(for: session.template?.order ?? session.templateOrderSnapshot))
                    .frame(width: 8, height: 8)
                Text("Done: \(session.templateNameSnapshot)")
                Spacer()
                if session.totalVolume > 0 {
                    Text("Vol \(WeightFormat.string(session.totalVolume))").textCase(nil)
                }
            }
        }
    }
}

// MARK: - Day chooser chips

private struct DayChooser: View {
    let templates: [WorkoutTemplate]
    let upNextID: UUID?
    @Binding var selection: UUID?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(templates) { t in
                    let on = selection == t.id
                    Button { selection = t.id } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Circle().fill(DayColor.color(for: t.order)).frame(width: 7, height: 7)
                                Text("Day \(t.order + 1)").font(.caption2.bold())
                                if t.id == upNextID { Text("UP NEXT").font(.system(size: 8, weight: .heavy)) }
                            }
                            Text(t.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(on ? DayColor.color(for: t.order).opacity(0.22) : Color.secondary.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(on ? DayColor.color(for: t.order) : .clear, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Month grid

/// Owns a query limited to the visible month, so only that month's workouts are loaded for the dots.
private struct MonthGridLoader: View {
    @Binding var month: Date
    @Binding var selected: Date
    @Query private var monthSessions: [WorkoutSession]

    init(month: Binding<Date>, selected: Binding<Date>) {
        _month = month
        _selected = selected
        let start = CalendarMath.startOfMonth(month.wrappedValue)
        let end = Calendar.current.date(byAdding: .month, value: 1, to: start) ?? start
        _monthSessions = Query(filter: #Predicate<WorkoutSession> {
            $0.startedAt >= start && $0.startedAt < end && $0.completedAt != nil
        })
    }

    var body: some View {
        MonthGrid(month: $month, selected: $selected, markers: markers)
    }

    private var markers: [Date: [Color]] {
        var m: [Date: [Color]] = [:]
        for s in monthSessions {
            let day = Calendar.current.startOfDay(for: s.startedAt)
            m[day, default: []].append(DayColor.color(for: s.template?.order ?? s.templateOrderSnapshot))
        }
        return m
    }
}

private struct MonthGrid: View {
    @Binding var month: Date
    @Binding var selected: Date
    let markers: [Date: [Color]]

    private let cal = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(Weekday.mondayFirst) { d in
                    Text(String(d.shortName.prefix(2))).font(.caption2.bold()).foregroundStyle(.secondary)
                }
                ForEach(Array(CalendarMath.gridDays(for: month).enumerated()), id: \.offset) { _, day in
                    if let day {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 40)
                    }
                }
            }
        }
    }

    private func dayCell(_ day: Date) -> some View {
        let isSelected = cal.isDate(day, inSameDayAs: selected)
        let isToday = cal.isDateInToday(day)
        let dots = markers[day] ?? []
        return Button { selected = day } label: {
            VStack(spacing: 3) {
                Text("\(cal.component(.day, from: day))")
                    .font(.callout.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Color.white : (isToday ? Color.accentColor : Color.primary))
                HStack(spacing: 2) {
                    ForEach(Array(dots.prefix(3).enumerated()), id: \.offset) { _, c in
                        Circle().fill(isSelected ? Color.white : c).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? Color.accentColor : .clear))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .stroke(isToday && !isSelected ? Color.accentColor : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func shift(_ months: Int) {
        if let m = cal.date(byAdding: .month, value: months, to: month) { month = m }
    }
}

// MARK: - Helpers

enum DayColor {
    static let palette: [Color] = [.blue, .green, .orange, .purple, .pink, .teal, .indigo]
    static func color(for order: Int) -> Color { palette[((order % palette.count) + palette.count) % palette.count] }
}

enum CalendarMath {
    static func startOfMonth(_ date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    /// Monday-first grid for a month: leading nils, then every day (start of day).
    static func gridDays(for month: Date, calendar: Calendar = .current) -> [Date?] {
        let first = startOfMonth(month, calendar: calendar)
        guard let range = calendar.range(of: .day, in: .month, for: first) else { return [] }
        let weekday = calendar.component(.weekday, from: first)      // 1 = Sunday
        let leading = (weekday + 5) % 7                               // Monday-first offset
        let days: [Date?] = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: first) }
        return Array(repeating: nil, count: leading) + days
    }
}
