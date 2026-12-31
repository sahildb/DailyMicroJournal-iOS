import Observation
import SwiftUI

/// An export, backup or restore. It belongs to the app rather than to the Settings screen, so it
/// carries on when another screen is shown.
@MainActor
@Observable
final class FileTasks {
    /// How it went, to tell the person.
    struct Outcome {
        var title: String
        var message: String
    }

    /// A finished file, waiting for the person to choose where it goes.
    struct Export {
        var file: URL
        var savedTitle: String
        var failedTitle: String
        /// Photos and videos that could not be found for it.
        var missing: Int
    }

    /// What to say while busy, nil when not.
    private(set) var working: String?
    var outcome: Outcome?
    private(set) var export: Export?

    private static let writeFailed = "The file could not be written. Check that there is enough free space."

    func exportPDF(from store: JournalStore) {
        // Oldest first, as a journal is read.
        let memories = oldestFirst(store.moments)
        let media = store.media
        make("Creating PDF…", file: "Moment-journal-\(stamp(store.today)).pdf",
             saved: "PDF saved", failed: "PDF not saved") { url in
            try PDFExport.write(memories, to: url, media: media.url)
            return 0
        }
    }

    func backUp(from store: JournalStore) {
        let entries = oldestFirst(store.entries)
        let media = store.media
        make("Saving backup…", file: "Moment-backup-\(stamp(store.today)).zip",
             saved: "Backup saved", failed: "Backup not saved") { url in
            try Backup.write(entries, to: url, media: media.url)
        }
    }

    /// The person chose a place for the file, or that failed.
    func exportFinished(_ result: Result<URL, Error>) {
        guard let export else { return }
        switch result {
        case .success:
            outcome = Outcome(title: export.savedTitle, message: export.missing == 0
                ? "Your journal is now in the file you chose."
                : "Saved, but \(export.missing) photos or videos could not be found on this phone.")
        case .failure:
            outcome = Outcome(title: export.failedTitle, message: Self.writeFailed)
        }
        discardExport()
    }

    /// Removes the app's own copy. Also for when the person closes the file picker.
    func discardExport() {
        if let export { try? FileManager.default.removeItem(at: export.file) }
        export = nil
    }

    func restore(from url: URL, into store: JournalStore) {
        guard working == nil else { return }
        working = "Restoring…"
        let media = store.media
        Task {
            var added: [URL] = []
            do {
                let contents = try await Task.detached { try Self.read(url, media: media) }.value
                added = contents.added
                let restored = try store.restore(contents.entries, missing: contents.missing)
                outcome = Outcome(title: "Backup restored", message: Self.summary(restored))
            } catch {
                // Nothing uses these if the journal could not be changed.
                for file in added { try? FileManager.default.removeItem(at: file) }
                let message = (error as? BackupError)?.errorDescription
                    ?? "The file could not be read. Nothing in your journal was changed."
                outcome = Outcome(title: "Not restored", message: message)
            }
            working = nil
        }
    }

    /// The file may be in another app's storage, or still in the cloud.
    private nonisolated static func read(_ url: URL, media: MediaStore) throws -> Backup.Contents {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordination: NSError?
        var result: Result<Backup.Contents, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordination) { readable in
            result = Result { try Backup.read(from: readable, media: media.url) }
        }
        if let coordination { throw coordination }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    static func summary(_ restored: Restored) -> String {
        var lines: [String] = []
        if restored.memories > 0 {
            lines.append("Added \(restored.memories) \(restored.memories == 1 ? "memory" : "memories").")
        }
        if restored.replaced > 0 {
            lines.append("Updated \(restored.replaced) with the newer version from the backup.")
        }
        // Days that only have a mood are not memories.
        if restored.entries > restored.memories && restored.memories == 0 {
            lines.append("Your moods were restored.")
        }
        if restored.missing > 0 { lines.append("Some photos or videos were not in the file.") }
        return lines.isEmpty ? "Everything in this backup is already in your journal." : lines.joined(separator: "\n")
    }

    private func oldestFirst(_ entries: [Entry]) -> [SavedEntry] {
        entries.map(\.saved).sorted { ($0.day, $0.createdAt) < ($1.day, $1.createdAt) }
    }

    private func stamp(_ day: Day) -> String {
        String(format: "%04d-%02d-%02d", day.year, day.month, day.dayOfMonth)
    }

    /// Writes a file of the app's own first, then asks where to put it.
    private func make(_ message: String, file name: String, saved: String, failed: String,
                      write: @escaping @Sendable (URL) throws -> Int) {
        guard working == nil else { return }
        discardExport()
        working = message
        Task {
            let url = URL.temporaryDirectory.appending(path: name)
            do {
                let missing = try await Task.detached {
                    try? FileManager.default.removeItem(at: url)
                    return try write(url)
                }.value
                export = Export(file: url, savedTitle: saved, failedTitle: failed, missing: missing)
            } catch {
                try? FileManager.default.removeItem(at: url)
                outcome = Outcome(title: failed, message: Self.writeFailed)
            }
            working = nil
        }
    }
}

/// Covers the app while a file is made or read, so that nothing is changed halfway through.
struct FileProgressView: View {
    let message: String
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            HStack(spacing: 16) {
                ProgressView()
                Text(message)
            }
            .padding(24)
            .card(palette)
            .padding(24)
        }
        .accessibilityAddTraits(.isModal)
    }
}
