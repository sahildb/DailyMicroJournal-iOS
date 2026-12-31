import Foundation
import SwiftData

/// An entry as it is stored. The database is the only copy of the person's journal: a change here
/// must be one SwiftData can migrate by itself, or come with a migration plan. Never delete the
/// store to get round a failed migration.
@Model
final class EntryRecord {
    @Attribute(.unique) var id: UUID
    var title: String
    var content: String
    var mood: Int?
    /// `Day.epoch`.
    var day: Int
    /// Milliseconds since 1970.
    var createdAt: Int
    var updatedAt: Int
    var isFavorite: Bool
    var tags: [String]
    var photos: [String]

    init(id: UUID = UUID(), day: Int, createdAt: Int, updatedAt: Int, draft: Draft) {
        self.id = id
        self.day = day
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        title = draft.title
        content = draft.content
        mood = draft.mood
        isFavorite = draft.isFavorite
        tags = draft.tags
        photos = draft.photos
    }

    var draft: Draft {
        Draft(title: title, content: content, mood: mood, isFavorite: isFavorite, tags: tags, photos: photos)
    }

    var entry: Entry {
        Entry(id: id, day: Day(epoch: day), createdAt: createdAt, updatedAt: updatedAt, draft: draft)
    }
}
