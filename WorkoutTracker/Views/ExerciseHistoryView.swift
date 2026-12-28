import SwiftUI
import Charts

struct ExerciseHistoryView: View {
    let exercise: TemplateExercise

    var body: some View {
        let progress = exercise.progress
        List {
            if exercise.trackingMode.usesLoad, !progress.weightHistory.isEmpty {
                Section("Top weight") {
                    Chart(progress.weightHistory, id: \.0) { point in
                        LineMark(x: .value("Date", point.0), y: .value("Weight", point.1))
                        PointMark(x: .value("Date", point.0), y: .value("Weight", point.1))
                    }
                    .frame(height: 180)
                }
            }
            if exercise.trackingMode.usesReps {
                Section("Total reps per session") {
                    Chart(progress.repHistory, id: \.0) { point in
                        BarMark(x: .value("Date", point.0), y: .value("Reps", point.1))
                    }
                    .frame(height: 140)
                }
            }
            if !progress.rirHistory.isEmpty {
                Section("Average RIR") {
                    Chart(progress.rirHistory, id: \.0) { point in
                        LineMark(x: .value("Date", point.0), y: .value("RIR", point.1))
                    }
                    .frame(height: 120)
                }
            }

            Section("Sessions") {
                ForEach(progress.sessions) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.date.formatted(date: .abbreviated, time: .omitted)).font(.subheadline.bold())
                        Text(s.setsDescription).font(.callout)
                        HStack(spacing: 12) {
                            Text("\(s.completedSets) sets")
                            if s.volume > 0 { Text("Vol \(WeightFormat.string(s.volume))") }
                            if let r = s.averageRIR { Text("RIR \(r.formatted(.number.precision(.fractionLength(1))))") }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(exercise.name)
    }
}
