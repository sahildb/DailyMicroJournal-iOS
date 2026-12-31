import Foundation

/// One entry as it goes into a file: its date, what was written, and when it was made and last changed.
struct SavedEntry: Hashable {
    var day: Day
    var createdAt: Int
    var updatedAt: Int
    var draft: Draft
}

extension Entry {
    var saved: SavedEntry { SavedEntry(day: day, createdAt: createdAt, updatedAt: updatedAt, draft: draft) }
}

/// A backup that cannot be used. The message is shown to the person.
enum BackupError: LocalizedError {
    case notABackup, damaged, newer

    var errorDescription: String? {
        switch self {
        case .notABackup: "This file is not a Moment backup."
        case .damaged: "This backup is damaged and cannot be read."
        case .newer: "This backup was made by a newer version of Moment. Update the app first."
        }
    }
}

/// A backup is a zip: the entries in journal.json, then their photos and videos in media/. The
/// Android app reads and writes the same, so a journal can move between the two.
///
/// A backup file outlives app versions. Keep reading old ones, and raise `format` only when an older
/// app could not read the new file correctly. A new optional key must have a default when read.
enum Backup {
    private static let index = "journal.json"
    private static let mediaFolder = "media/"
    static let format = 1

    /// What a backup held. `added` are the media files that were not on this phone before.
    struct Contents {
        var entries: [SavedEntry]
        var added: [URL]
        var missing: Int
    }

    /// What restoring does: the entries to add, and those on this phone to replace with a newer version.
    struct Plan {
        var add: [SavedEntry]
        var replace: [UUID: SavedEntry]
    }

    /// Writes `entries` and their media to `url`. Returns how many photos and videos could not be found.
    static func write(_ entries: [SavedEntry], to url: URL, media: (String) -> URL) throws -> Int {
        let zip = try ZipWriter(url: url)
        try zip.add(index, data: encode(entries))
        var missing = 0
        var written: Set<String> = []
        for name in entries.flatMap(\.draft.photos) where written.insert(name).inserted {
            let file = media(name)
            guard isFile(file) else {
                missing += 1
                continue
            }
            try zip.add(mediaFolder + name, file: file)
        }
        try zip.finish()
        return missing
    }

    /// Reads a backup, copying its photos and videos to where `media` puts them. A file that is
    /// already there is left alone, as a name is never used twice. Nothing stays behind if reading
    /// fails.
    static func read(from url: URL, media: (String) -> URL) throws -> Contents {
        var added: [URL] = []
        do {
            let zip = try ZipReader(url: url)
            guard let first = zip.entries.first, first.name == index else { throw BackupError.notABackup }
            let entries = try decode(zip.data(of: first, limit: 64 << 20))
            let wanted = Set(entries.flatMap(\.draft.photos))
            for item in zip.entries.dropFirst() where item.name.hasPrefix(mediaFolder) {
                let name = String(item.name.dropFirst(mediaFolder.count))
                // Only names that passed `isMediaName` are wanted, so no path can leave the folder.
                guard wanted.contains(name) else { continue }
                let file = media(name)
                if FileManager.default.fileExists(atPath: file.path) { continue }
                // Copied under another name first, so that half a file is never taken for the real one.
                let part = file.appendingPathExtension("part")
                defer { try? FileManager.default.removeItem(at: part) }
                try zip.extract(item, to: part)
                try FileManager.default.moveItem(at: part, to: file)
                added.append(file)
            }
            let found = wanted.filter { isFile(media($0)) }
            let usable = entries.map { entry in
                var entry = entry
                entry.draft.photos = entry.draft.photos.filter(found.contains)
                return entry
            }
            return Contents(entries: usable, added: added, missing: wanted.count - found.count)
        } catch {
            for file in added { try? FileManager.default.removeItem(at: file) }
            if let error = error as? ZipError {
                throw error == .notZip ? BackupError.notABackup : BackupError.damaged
            }
            throw error
        }
    }

    /// An entry is known by the moment it was created. Nothing is ever taken away, and an entry on
    /// the phone only changes if the backup's version was written later.
    static func plan(onPhone: [Entry], backup: [SavedEntry]) -> Plan {
        let known = Dictionary(onPhone.map { ($0.createdAt, $0) }, uniquingKeysWith: { first, _ in first })
        // Saving an empty draft deletes an entry, so those are left out.
        let usable = backup.filter { !$0.draft.isEmpty }
        var replace: [UUID: SavedEntry] = [:]
        for saved in usable {
            if let existing = known[saved.createdAt], saved.updatedAt > existing.updatedAt {
                replace[existing.id] = saved
            }
        }
        return Plan(add: usable.filter { known[$0.createdAt] == nil }, replace: replace)
    }

    // MARK: - journal.json

    private struct Header: Decodable {
        var app: String?
        var format: Int?
    }

    private struct Journal: Codable {
        var app: String
        var format: Int
        var entries: [Item]
    }

    private struct Item: Codable {
        var day: Int
        var createdAt: Int
        var updatedAt: Int
        var title: String
        var content: String
        /// Left out when no mood was chosen.
        var mood: Int?
        var favorite: Bool
        var tags: [String]
        var photos: [String]
    }

    private static func encode(_ entries: [SavedEntry]) throws -> Data {
        let items = entries.map {
            Item(day: $0.day.epoch, createdAt: $0.createdAt, updatedAt: $0.updatedAt, title: $0.draft.title,
                 content: $0.draft.content, mood: $0.draft.mood, favorite: $0.draft.isFavorite,
                 tags: $0.draft.tags, photos: $0.draft.photos)
        }
        return try JSONEncoder().encode(Journal(app: "Moment", format: format, entries: items))
    }

    private static func decode(_ data: Data) throws -> [SavedEntry] {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { throw BackupError.damaged }
        guard header.app == "Moment" else { throw BackupError.notABackup }
        guard let version = header.format else { throw BackupError.damaged }
        guard version <= format else { throw BackupError.newer }
        guard let journal = try? decoder.decode(Journal.self, from: data) else { throw BackupError.damaged }
        return try journal.entries.map { item in
            let day = Day(epoch: item.day)
            // A date that does not exist would stop the app every time it showed the entry.
            guard Day.supported.contains(day) else { throw BackupError.damaged }
            return SavedEntry(day: day, createdAt: item.createdAt, updatedAt: item.updatedAt, draft: Draft(
                title: item.title,
                content: item.content,
                mood: item.mood.flatMap { (1...5).contains($0) ? $0 : nil },
                isFavorite: item.favorite,
                tags: distinct(item.tags.filter { !$0.isBlank }),
                photos: distinct(item.photos.filter(isMediaName))))
        }
    }

    /// A plain file name. A backup can come from anywhere, so a path in it must not be followed.
    private static func isMediaName(_ name: String) -> Bool {
        func isPlain(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }
        guard let first = name.first, isPlain(first), name.utf8.count <= 200 else { return false }
        return name.allSatisfy { isPlain($0) || $0 == "." || $0 == "_" || $0 == "-" }
    }

    private static func distinct(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.filter { seen.insert($0).inserted }
    }

    private static func isFile(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }
}
