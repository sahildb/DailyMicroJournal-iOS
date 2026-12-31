import SwiftUI

/// A saved entry, laid out for reading.
struct EntryDetailView: View {
    let model: EditorModel
    let onViewMedia: (String) -> Void
    @Environment(JournalStore.self) private var store
    @Environment(\.palette) private var palette

    var body: some View {
        let draft = model.draft
        VStack(spacing: 0) {
            ScrollView {
                // The sides are padded item by item, so that the media can show its neighbour at the
                // screen's edge.
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(model.day.weekdayName)
                                .font(.label)
                                .foregroundStyle(palette.secondaryText)
                            Text(model.day.longText).font(.section)
                        }
                        Spacer()
                        if let mood = Mood(value: draft.mood) { MoodChip(mood: mood, face: true) }
                    }
                    .padding(.horizontal, screenPadding)

                    if !draft.title.isBlank {
                        Text(draft.title)
                            .font(.largeHeading)
                            .textSelection(.enabled)
                            .padding(.horizontal, screenPadding)
                    }
                    if !draft.photos.isEmpty {
                        MediaPager(names: draft.photos, onOpen: onViewMedia)
                    }
                    if !draft.content.isBlank {
                        Text(draft.content)
                            .font(.dm(16))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .padding(20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card(palette)
                            .padding(.horizontal, screenPadding)
                    }
                    if draft.title.isBlank && draft.content.isBlank && draft.photos.isEmpty {
                        Text("Nothing written yet. Tap Edit Memory to add more.")
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, screenPadding)
                    }
                    if !draft.tags.isEmpty {
                        FlowLayout {
                            ForEach(draft.tags, id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.footnoteText)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(palette.linen, in: Capsule())
                            }
                        }
                        .padding(.horizontal, screenPadding)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
            Rectangle().fill(palette.edge).frame(height: 1)
            footer
        }
    }

    private var footer: some View {
        let all = store.entries.filter { $0.isMoment || $0.id == model.entryID }
        let index = all.firstIndex { $0.id == model.entryID }
        // The list is newest first, so the right arrow goes further back.
        let newer = index.flatMap { $0 > 0 ? all[$0 - 1] : nil }
        let older = index.flatMap { $0 + 1 < all.count ? all[$0 + 1] : nil }
        return HStack(spacing: 8) {
            arrow(forward: false, "Previous memory", to: newer)
            arrow(forward: true, "Next memory", to: older)
            Button {
                model.edit()
            } label: {
                HStack(spacing: 8) {
                    Icon("ic_pencil", size: 18)
                    Text("Edit Memory")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.leading, 4)
        }
        .padding(.horizontal, screenPadding)
        .padding(.vertical, 10)
    }

    private func arrow(forward: Bool, _ label: String, to entry: Entry?) -> some View {
        Button {
            if let entry { model.show(entry) }
        } label: {
            Chevron(forward: forward)
                .foregroundStyle(entry == nil ? palette.secondaryText.opacity(0.4) : palette.text)
                .frame(width: 44, height: 44)
                .background(palette.card, in: Circle())
                .overlay { Circle().strokeBorder(palette.edge) }
        }
        .buttonStyle(.plain)
        .disabled(entry == nil)
        .accessibilityLabel(label)
    }
}
