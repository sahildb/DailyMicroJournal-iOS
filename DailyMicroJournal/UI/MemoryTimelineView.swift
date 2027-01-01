import SwiftUI

/// Whether a memory passes the search box and the filters. A mood of 0 is any mood.
func memoryMatches(_ entry: Entry, query: String, tag: String?, mood: Int) -> Bool {
    let words = query.trimmed
    if mood != 0 && entry.draft.mood != mood { return false }
    if let tag, !entry.tags.contains(tag) { return false }
    if words.isEmpty { return true }
    let tagWords = words.hasPrefix("#") ? String(words.dropFirst()) : words
    return entry.title.localizedStandardContains(words)
        || entry.content.localizedStandardContains(words)
        || entry.tags.contains { $0.localizedStandardContains(tagWords) }
        || entry.mood?.label.compare(words, options: .caseInsensitive) == .orderedSame
}

/// Every memory, newest first under its date, with search and filters.
struct MemoryTimelineView: View {
    @Environment(JournalStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.palette) private var palette

    @State private var query = ""
    @State private var tag: String?
    /// 0 shows every mood.
    @State private var mood = 0
    @FocusState private var searching: Bool

    var body: some View {
        let entries = store.moments
        let tags = Set(entries.flatMap(\.tags)).sorted()
        // A selected tag may disappear after its last entry is edited.
        let activeTag = tag.flatMap { tags.contains($0) ? $0 : nil }
        let shown = entries.filter { memoryMatches($0, query: query, tag: activeTag, mood: mood) }
        let words = query.trimmed

        VStack(spacing: 12) {
            // Search and the tag choice share a line, as on Android.
            HStack(spacing: 8) {
                searchField
                if !tags.isEmpty { tagMenu(tags, activeTag) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, screenPadding)
            MoodFilter(allLabel: "All", mood: $mood)

            if entries.isEmpty {
                ContentUnavailableView("No memories yet", systemImage: "calendar",
                                       description: Text("Your memories will appear here."))
            } else if !shown.isEmpty {
                // The extra bottom space lets the last card scroll clear of the + button.
                MemoryList(memories: shown, bottomSpace: 96)
            } else {
                ContentUnavailableView {
                    Label(words.isEmpty ? "Nothing matches" : "No results for “\(words)”",
                          systemImage: "magnifyingglass")
                } description: {
                    Text(words.isEmpty ? "Turn off a filter to see more."
                         : mood != 0 || activeTag != nil ? "Try another word, or remove the filters."
                         : "Try another word.")
                } actions: {
                    Button("Show all memories") {
                        searching = false
                        query = ""
                        tag = nil
                        mood = 0
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(.top, 8)
        .scrollDismissesKeyboard(.immediately)
        .overlay(alignment: .bottomTrailing) {
            AddButton { router.write(on: store.today, in: store) }
        }
        .page(palette)
        .screenHeader("Timeline") {
            router.pop()
        } actions: {
            Button {
                router.push(.favorites)
            } label: {
                Icon("ic_heart", size: 24).foregroundStyle(palette.text).disc(palette)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Favorites")
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.secondaryText)
                .accessibilityHidden(true)
            TextField("Search memories…", text: $query)
                .focused($searching)
                .submitLabel(.search)
                .accessibilityAddTraits(.isSearchField)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, query.isEmpty ? 16 : 6)
        .frame(minHeight: 48, maxHeight: .infinity)
        .background(palette.card, in: Capsule())
        .overlay { Capsule().strokeBorder(searching ? palette.line : palette.edge) }
        // A tap anywhere in the box starts typing.
        .contentShape(Capsule())
        .onTapGesture { searching = true }
    }

    private func tagMenu(_ tags: [String], _ selected: String?) -> some View {
        Menu {
            Picker("Tag", selection: Binding(get: { selected }, set: { tag = $0 })) {
                Text("All tags").tag(String?.none)
                ForEach(tags, id: \.self) { name in
                    Text(name).tag(String?.some(name))
                }
            }
        } label: {
            HStack(spacing: 4) {
                // A long tag is cut short, so that the search box keeps its room.
                NoWiderThan(width: 88) {
                    Text(selected ?? "All tags").lineLimit(1)
                }
                Image(systemName: "chevron.down").font(.caption)
            }
            .font(.dm(14, .medium, relativeTo: .subheadline))
            .foregroundStyle(palette.text)
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .frame(maxHeight: .infinity)
            .background(palette.card, in: Capsule())
            .overlay { Capsule().strokeBorder(palette.edge) }
        }
    }
}

/// Gives its one child the width it wants, up to `width`. A `frame(maxWidth:)` would always fill it.
private struct NoWiderThan: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let limit = ProposedViewSize(width: min(proposal.width ?? width, width), height: proposal.height)
        return subviews.first?.sizeThatFits(limit) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// The memories marked with a heart.
struct FavoritesView: View {
    @Environment(JournalStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.palette) private var palette

    var body: some View {
        let favorites = store.moments.filter(\.isFavorite)
        VStack {
            if favorites.isEmpty {
                ContentUnavailableView("No favorites yet", systemImage: "heart",
                                       description: Text("Tap the heart on a memory to keep it here."))
            } else {
                MemoryList(memories: favorites, bottomSpace: 16, showTags: false)
            }
        }
        .page(palette)
        .screenHeader("Favorites") { router.pop() }
    }
}

/// Memories under their days, each with its heart.
private struct MemoryList: View {
    let memories: [Entry]
    let bottomSpace: CGFloat
    var showTags = true

    @Environment(JournalStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Toaster.self) private var toaster

    var body: some View {
        // The list is in day order already.
        let days = memories.reduce(into: [(day: Day, entries: [Entry])]()) { days, entry in
            if days.last?.day == entry.day {
                days[days.count - 1].entries.append(entry)
            } else {
                days.append((entry.day, [entry]))
            }
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(days, id: \.day) { group in
                    Text(title(group.day))
                        .font(.dm(16, .semibold, relativeTo: .headline))
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.entries) { entry in
                        TimelineCard(entry: entry, showTags: showTags) {
                            toaster.attempt { try store.toggleFavorite(entry.id) }
                        } onOpen: {
                            router.open(entry)
                        }
                    }
                }
            }
            .padding(.horizontal, screenPadding)
            .padding(.bottom, bottomSpace)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func title(_ day: Day) -> String {
        if day == store.today { return "Today" }
        if day == store.today - 1 { return "Yesterday" }
        return day.longText
    }
}

/// The first picture, beside how it felt, its heart and the words; the tags go across underneath. The
/// day is in the heading above. Without a mood there is no first row, and the heart sits beside the
/// title.
private struct TimelineCard: View {
    let entry: Entry
    let showTags: Bool
    let onFavorite: () -> Void
    let onOpen: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                CardImage(names: entry.photos)
                VStack(alignment: .leading, spacing: 6) {
                    if let mood = entry.mood {
                        HStack {
                            MoodChip(mood: mood, face: true)
                            Spacer()
                            CardHeart(isFavorite: entry.isFavorite, action: onFavorite)
                        }
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Text(entry.title)
                            .font(.section)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if entry.mood == nil {
                            CardHeart(isFavorite: entry.isFavorite, action: onFavorite)
                        }
                    }
                    if !entry.content.isBlank {
                        Text(entry.content).foregroundStyle(palette.secondaryText).lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            if showTags && !entry.tags.isEmpty {
                Text(entry.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.footnoteText)
                    .foregroundStyle(palette.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .card(palette, outlined: true)
        .opensOnTap(onOpen)
    }
}
