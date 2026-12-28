import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Settings section: automatic backups to a folder (e.g. iCloud Drive), manual export and restore.
struct BackupSection: View {
    @Environment(\.modelContext) private var context
    @State private var folderName = AutoBackup.folderName
    @State private var lastBackup = AutoBackup.lastBackupAt
    @State private var message: String?

    var body: some View {
        Section {
            ChooseFolderRow(folderName: $folderName, onPicked: backUpNow, message: $message)

            if folderName != nil {
                Button { backUpNow() } label: { Label("Back up now", systemImage: "arrow.clockwise.icloud") }
            }

            ExportRow(message: $message)
            RestoreRow(message: $message) { refresh() }

            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Backup")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let lastBackup {
                    Text("Last automatic backup: \(lastBackup.formatted(date: .abbreviated, time: .shortened))")
                }
                Text("Backs up after every workout and whenever you leave the app. Pick a folder in iCloud Drive so a copy survives even if the app is deleted.")
                if let expiry = InstallExpiry.date {
                    Text("This install works until \(expiry.formatted(date: .abbreviated, time: .shortened)).")
                }
            }
        }
    }

    private func backUpNow() {
        do {
            if try AutoBackup.run(context: context) { message = "Backed up to \(folderName ?? "folder")." }
        } catch {
            message = "Backup failed: \(error.localizedDescription)"
        }
        refresh()
    }

    private func refresh() {
        folderName = AutoBackup.folderName
        lastBackup = AutoBackup.lastBackupAt
    }
}

// Each picker lives on its own row – SwiftUI allows only one file importer per view.

private struct ChooseFolderRow: View {
    @Binding var folderName: String?
    let onPicked: () -> Void
    @Binding var message: String?
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            LabeledContent {
                Text(folderName ?? "Not set").foregroundStyle(folderName == nil ? Color.orange : Color.secondary)
            } label: {
                Label("Auto-backup folder", systemImage: "folder.badge.gearshape")
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                do {
                    try AutoBackup.setFolder(url)
                    folderName = AutoBackup.folderName
                    onPicked()
                } catch { message = "Couldn't use that folder: \(error.localizedDescription)" }
            case .failure(let error):
                message = error.localizedDescription
            }
        }
    }
}

private struct ExportRow: View {
    @Environment(\.modelContext) private var context
    @Binding var message: String?
    @State private var document: BackupDocument?
    @State private var exporting = false

    var body: some View {
        Button {
            do {
                document = BackupDocument(data: try BackupService.exportData(from: context))
                exporting = true
            } catch { message = "Export failed: \(error.localizedDescription)" }
        } label: { Label("Export backup file…", systemImage: "square.and.arrow.up") }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "Workouts Backup \(Date().formatted(.iso8601.year().month().day()))") { result in
            if case .success = result { message = "Backup file saved." }
        }
    }
}

private struct RestoreRow: View {
    @Environment(\.modelContext) private var context
    @Binding var message: String?
    let onRestored: () -> Void
    @State private var picking = false
    @State private var pendingData: Data?
    @State private var confirming = false

    var body: some View {
        Button(role: .destructive) { picking = true } label: {
            Label("Restore from backup…", systemImage: "clock.arrow.circlepath")
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                pendingData = data
                confirming = true
            } else {
                message = "Couldn't read that file."
            }
        }
        .confirmationDialog("Replace everything in the app with this backup?",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Replace with backup", role: .destructive) {
                guard let data = pendingData else { return }
                do {
                    let r = try BackupService.restore(from: data, into: context)
                    message = "Restored \(r.days) days and \(r.workouts) workouts."
                    onRestored()
                } catch { message = error.localizedDescription }
                pendingData = nil
            }
            Button("Cancel", role: .cancel) { pendingData = nil }
        } message: {
            Text("Your current plan and history will be replaced.")
        }
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let d = configuration.file.regularFileContents else { throw BackupError.unreadable }
        data = d
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
