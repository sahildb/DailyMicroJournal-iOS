import Foundation

enum Mood: Int, CaseIterable, Identifiable, Codable {
    // Listed from best to worst, the order they are shown in.
    case great = 5, good = 4, okay = 3, low = 2, bad = 1

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .great: "Great"
        case .good: "Good"
        case .okay: "Okay"
        case .low: "Low"
        case .bad: "Bad"
        }
    }

    init?(value: Int?) {
        guard let value else { return nil }
        self.init(rawValue: value)
    }
}

/// The editable content of one entry.
struct Draft: Hashable, Codable {
    var title = ""
    var content = ""
    /// 1 (bad) to 5 (great), nil when not chosen.
    var mood: Int?
    var isFavorite = false
    var tags: [String] = []
    /// File names of the photos and videos, in the order they were added.
    var photos: [String] = []

    var isEmpty: Bool {
        title.isBlank && content.isBlank && mood == nil && !isFavorite && tags.isEmpty && photos.isEmpty
    }

    /// Only a mood, as picked on the home screen.
    var isMoodOnly: Bool {
        var rest = self
        rest.mood = nil
        return mood != nil && rest.isEmpty
    }
}

/// A saved entry.
struct Entry: Identifiable, Hashable {
    let id: UUID
    var day: Day
    /// Milliseconds since 1970. A backup knows an entry by this.
    var createdAt: Int
    var updatedAt: Int
    var draft: Draft

    var title: String { draft.title }
    var content: String { draft.content }
    var mood: Mood? { Mood(value: draft.mood) }
    var isFavorite: Bool { draft.isFavorite }
    var tags: [String] { draft.tags }
    var photos: [String] { draft.photos }

    /// A feeling picked on its own is kept for the calendar and charts, but is not listed or
    /// counted as a memory.
    var isMoment: Bool { !draft.isMoodOnly }
}

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum Prompt: String, Codable, Hashable {
    case question, gratitude

    private static let questions = [
        "What made you smile today?",
        "What is one thing you learned today?",
        "Who made your day a little better?",
        "What was the calmest moment of your day?",
        "What are you looking forward to?",
        "What did you do just for yourself?",
        "What would you like to remember about today?",
    ]

    /// Starts a blank entry off with this prompt. Anything already written is left alone.
    func apply(to draft: Draft, on day: Day) -> Draft {
        guard draft.title.isBlank, draft.content.isBlank else { return draft }
        var filled = draft
        switch self {
        case .question:
            // The question follows the day, so it stays the same however often the form is opened.
            let count = Self.questions.count
            filled.title = Self.questions[((day.epoch % count) + count) % count]
        case .gratitude:
            filled.title = "Three little things"
            filled.content = "1. \n2. \n3. "
        }
        return filled
    }
}
