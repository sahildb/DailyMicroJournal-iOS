import Foundation
import Observation
import SwiftData

/// How many memories and entries a restore added (entries include days with only a mood), how many
/// were replaced by a newer version, and how many photos and videos the file did not have.
struct Restored: Equatable {
    var memories: Int
    var entries: Int
    var replaced: Int
    var missing: Int
}

/// The journal. All writes go through here, one at a time, on the main actor.
@MainActor
@Observable
final class JournalStore {
    /// All entries, newest day first.
    private(set) var entries: [Entry] = []
    private(set) var today = Day.today

    @ObservationIgnored let media: MediaStore
    @ObservationIgnored private let context: ModelContext
    /// Told after every change, so that the reminder can be booked again.
    @ObservationIgnored var didChange: (() -> Void)?

    init(container: ModelContainer, media: MediaStore) throws {
        context = ModelContext(container)
        context.autosaveEnabled = false
        self.media = media
        try reload()
    }

    /// What the lists show: the entries without the days that only have a feeling.
    var moments: [Entry] { entries.filter(\.isMoment) }

    var allTags: [String] { Set(entries.flatMap(\.tags)).sorted() }

    func entry(_ id: UUID?) -> Entry? {
        guard let id else { return nil }
        return entries.first { $0.id == id }
    }

    /// A day's entry that is only a mood, so that "New Entry" writes into it.
    func moodOnly(on day: Day) -> Entry? {
        entries.first { $0.day == day && $0.draft.isMoodOnly }
    }

    func refreshToday() {
        let now = Day.today
        if now != today { today = now }
    }

    // MARK: - Writing

    /// Stores `draft` as entry `id`, or as a new entry when `id` is nil. An entry that ends up empty
    /// is removed. Returns the entry's id, or nil if there is none.
    @discardableResult
    func save(_ draft: Draft, id: UUID?, day: Day) throws -> UUID? {
        let existing = try record(id)
        let removed = Set(existing?.photos ?? []).subtracting(draft.photos)
        let saved = write(draft, over: existing, day: day)
        try commit()
        media.delete(Array(removed))
        return saved
    }

    func delete(_ id: UUID) throws {
        guard let existing = try record(id) else { return }
        let files = existing.photos
        context.delete(existing)
        try commit()
        media.delete(files)
    }

    /// Picks or clears the mood of the day's latest entry, creating an entry if there is none.
    func setMood(_ mood: Mood, on day: Day) throws {
        let ofDay = entries.filter { $0.day == day }.sorted { $0.createdAt > $1.createdAt }
        let target = ofDay.first { $0.draft.mood != nil } ?? ofDay.first
        var draft = target?.draft ?? Draft()
        draft.mood = draft.mood == mood.rawValue ? nil : mood.rawValue
        write(draft, over: try record(target?.id), day: day)
        try commit()
    }

    func toggleFavorite(_ id: UUID) throws {
        guard let existing = try record(id) else { return }
        var draft = existing.draft
        draft.isFavorite.toggle()
        // A heart alone is not worth keeping, but a tap in a list must not delete the entry.
        guard !draft.isEmpty else { return }
        write(draft, over: existing, day: Day(epoch: existing.day))
        try commit()
    }

    /// Adds what a backup holds to the journal. Nothing is removed; see `Backup.plan`.
    func restore(_ backup: [SavedEntry], missing: Int) throws -> Restored {
        let plan = Backup.plan(onPhone: entries, backup: backup)
        for saved in plan.add {
            context.insert(EntryRecord(day: saved.day.epoch, createdAt: saved.createdAt,
                                       updatedAt: saved.updatedAt, draft: saved.draft))
        }
        var removed: Set<String> = []
        for (id, saved) in plan.replace {
            guard let existing = try record(id) else { continue }
            removed.formUnion(Set(existing.photos).subtracting(saved.draft.photos))
            write(saved.draft, over: existing, day: saved.day, updatedAt: saved.updatedAt)
        }
        try commit()
        // Only the files no other entry uses.
        media.delete(Array(removed.subtracting(entries.flatMap(\.photos))))
        return Restored(memories: plan.add.filter { !$0.draft.isMoodOnly }.count, entries: plan.add.count,
                        replaced: plan.replace.count, missing: missing)
    }

    /// Removes media no entry uses, left behind when the app was closed before saving. Only for
    /// launch: an open form holds files that no entry uses yet.
    func removeOrphans() {
        media.removeOrphans(used: Set(entries.flatMap(\.photos)), olderThan: .distantFuture)
    }

    // MARK: - Internals

    @discardableResult
    private func write(_ draft: Draft, over existing: EntryRecord?, day: Day,
                       updatedAt: Int = Int(Date().timeIntervalSince1970 * 1000)) -> UUID? {
        if draft.isEmpty {
            if let existing { context.delete(existing) }
            return nil
        }
        guard let existing else {
            let new = EntryRecord(day: day.epoch, createdAt: updatedAt, updatedAt: updatedAt, draft: draft)
            context.insert(new)
            return new.id
        }
        existing.title = draft.title
        existing.content = draft.content
        existing.mood = draft.mood
        existing.isFavorite = draft.isFavorite
        existing.tags = draft.tags
        existing.photos = draft.photos
        existing.day = day.epoch
        existing.updatedAt = updatedAt
        return existing.id
    }

    private func record(_ id: UUID?) throws -> EntryRecord? {
        guard let id else { return nil }
        var request = FetchDescriptor<EntryRecord>(predicate: #Predicate { $0.id == id })
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    private func commit() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        try reload()
        didChange?()
    }

    private func reload() throws {
        let request = FetchDescriptor<EntryRecord>(sortBy: [
            SortDescriptor(\.day, order: .reverse),
            SortDescriptor(\.createdAt, order: .reverse),
        ])
        entries = try context.fetch(request).map(\.entry)
    }
}
