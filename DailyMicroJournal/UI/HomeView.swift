import SwiftUI

struct HomeView: View {
    @Environment(JournalStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(Router.self) private var router
    @Environment(Toaster.self) private var toaster
    @Environment(\.palette) private var palette

    var body: some View {
        let today = store.today
        let mood = store.entries.lazy.filter { $0.day == today }.compactMap(\.draft.mood).first
        // Entries written ahead for a later day wait for it.
        let moments = store.entries.filter { $0.isMoment && $0.day <= today }
        let momentDays = Set(moments.map(\.day))
        let recent = moments.prefix(3)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(today)
                MoodCard(title: "How are you feeling today?", chosen: mood) { picked in
                    toaster.attempt { try store.setMood(picked, on: today) }
                }
                TodayCard { router.write(on: today, in: store) }
                HabitCard(today: today, momentDays: momentDays) { router.tab = .insights }
                if settings.prompts {
                    HStack(spacing: 12) {
                        PromptCard(symbol: "questionmark.circle", title: "Daily Question",
                                   subtitle: "A prompt for today") {
                            router.write(on: today, in: store, prompt: .question)
                        }
                        PromptCard(symbol: "heart", title: "Gratitude", subtitle: "Three little things") {
                            router.write(on: today, in: store, prompt: .gratitude)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if let memory = fromThisDay(moments, today: today, day: { $0.day }) {
                    MemoryCard(entry: memory, today: today) { router.open(memory) }
                }
                // One group, so the heading and cards sit closer together than the sections do.
                if !recent.isEmpty {
                    VStack(spacing: 12) {
                        HStack {
                            Text("Recent memories").font(.section)
                            Spacer()
                            Button { router.push(.timeline) } label: {
                                Text("See timeline").font(.smallTitle).underline()
                            }
                            .foregroundStyle(palette.accent)
                        }
                        ForEach(recent) { entry in
                            RecentCard(entry: entry) {
                                toaster.attempt { try store.toggleFavorite(entry.id) }
                            } onOpen: {
                                router.open(entry)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, screenPadding)
            .padding(.top, 16)
            // Lets the last card scroll clear of the New Entry button.
            .padding(.bottom, 96)
        }
        .overlay(alignment: .bottomTrailing) {
            AddButton { router.write(on: today, in: store) }
        }
        .page(palette)
        .statusBarBacking(palette.page)
    }

    /// App name, motto and date.
    private func header(_ today: Day) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // The name as it is drawn, in the theme's colour.
            Image("Wordmark")
                .resizable()
                .renderingMode(.template)
                .foregroundStyle(palette.accent)
                .frame(width: 100, height: 20)
                .padding(.top, 4)
                .padding(.bottom, 10)
                .accessibilityLabel("Moment")
                .accessibilityAddTraits(.isHeader)
            Text("One day. One moment. One memory.").font(.section)
            Text(today.fullText)
                .font(.footnoteText)
                .foregroundStyle(palette.secondaryText)
        }
    }
}

/// The invitation to write.
private struct TodayCard: View {
    let onWrite: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Icon("ic_open_book", size: 16)
                Text("TODAY'S LITTLE MOMENT").tracking(0.5)
            }
            .font(.label)
            .foregroundStyle(palette.onSoft)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(palette.soft, in: Capsule())

            Text("What made today special?")
                .font(.cardTitle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 12)
            Text("Every little moment matters. Capture a quiet thought or small joy from today.")
                .foregroundStyle(palette.secondaryText)
                .padding(.top, 6)
                .padding(.bottom, 18)
            Button(action: onWrite) {
                HStack(spacing: 10) {
                    Icon("ic_pencil", size: 18)
                    Text("Write today's memory")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(16)
        .background(alignment: .topTrailing) {
            Leaf(fill: palette.soft, vein: palette.line.opacity(0.5))
                .frame(width: 52, height: 52)
        }
        // The leaf is tucked under the card's corner, not spilling over it.
        .card(palette, radius: 24, outlined: true)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// The leaf tucked into the card's top corner. Points are measured from that corner.
private struct Leaf: View {
    let fill: Color
    let vein: Color

    var body: some View {
        Canvas { context, size in
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: size.width + x, y: y) }
            var leaf = Path()
            leaf.move(to: at(-41, 45))
            leaf.addQuadCurve(to: at(2, -4), control: at(-32, 12))
            leaf.addQuadCurve(to: at(-41, 45), control: at(-6, 40))
            leaf.closeSubpath()
            context.fill(leaf, with: .color(fill))
            var curve = Path()
            curve.move(to: at(-46, 38))
            curve.addQuadCurve(to: at(-25, 12), control: at(-40, 19))
            context.stroke(curve, with: .color(vein), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// This week, Monday to Sunday, with today ringed. Leads to Insights.
private struct HabitCard: View {
    let today: Day
    let momentDays: Set<Day>
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let week = weekOf(today)
        let count = week.filter(momentDays.contains).count
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your little habit").font(.section)
                        Text(count == 0 ? "Write a memory to start"
                             : count == 1 ? "1 day of making memories" : "\(count) days of making memories")
                            .foregroundStyle(palette.secondaryText)
                    }
                    Spacer()
                    Icon("ic_flame", size: 22)
                        .foregroundStyle(palette.accent)
                        .frame(width: 44, height: 44)
                        .background(palette.page, in: Circle())
                }
                HStack(spacing: 0) {
                    ForEach(Array(week), id: \.self) { day in
                        dayMark(day)
                    }
                }
                // The count above already says this to VoiceOver.
                .accessibilityHidden(true)
            }
            .padding(20)
            .card(palette, fill: palette.soft)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows Insights")
    }

    private func dayMark(_ day: Day) -> some View {
        let done = momentDays.contains(day)
        return VStack(spacing: 4) {
            ZStack {
                if day == today {
                    Circle().strokeBorder(palette.accent, lineWidth: 2).frame(width: 32, height: 32)
                }
                ZStack {
                    Circle().fill(done ? Color.white : palette.card)
                    if done {
                        // Lightened, so the dark tick stands out on it.
                        Circle().fill(palette.line.opacity(0.6))
                        Icon("ic_check", size: 16).foregroundStyle(palette.deep)
                    }
                }
                .frame(width: 28, height: 28)
            }
            .frame(width: 32, height: 32)
            Text(day.weekdayLetter)
                .font(.label)
                .foregroundStyle(day == today ? palette.text : palette.secondaryText)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A shortcut to a new entry with something to start from.
private struct PromptCard: View {
    let symbol: String
    let title: String
    let subtitle: String
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(palette.accent)
                Text(title).font(.smallTitle)
                Text(subtitle).font(.label).foregroundStyle(palette.secondaryText)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .card(palette)
        }
        .buttonStyle(.plain)
    }
}

/// A memory from today's date in an earlier year.
private struct MemoryCard: View {
    let entry: Entry
    let today: Day
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        let years = today.year - entry.day.year
        VStack(alignment: .leading, spacing: 10) {
            Text(years == 1 ? "A moment from last year" : "A moment from \(years) years ago")
                .font(.section)
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 0) {
                    // One picture across the top, all of it.
                    if let name = entry.photos.first {
                        StoredImage(name: name, maxPixel: 1600) { image in
                            Color.clear
                                .aspectRatio(pictureRatio(image), contentMode: .fit)
                                .overlay { MediaBanner(name: name, image: image) }
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(entry.day.longText)
                                .font(.label)
                                .foregroundStyle(palette.secondaryText)
                            Spacer()
                            if let mood = entry.mood { MoodChip(mood: mood) }
                        }
                        if !entry.title.isBlank { Text(entry.title).font(.section) }
                        if !entry.content.isBlank {
                            Text(entry.content)
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(2)
                        }
                        HStack(spacing: 6) {
                            Text("Revisit memory").font(.smallTitle).underline()
                            Icon("ic_arrow_forward", size: 16).flipsForRightToLeftLayoutDirection(true)
                        }
                        .foregroundStyle(palette.accent)
                        .padding(.top, 2)
                    }
                    .padding(16)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .card(palette, radius: 24, outlined: true)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// A memory on Home: its first picture, beside when it was, how it felt, its heart and the words.
private struct RecentCard: View {
    let entry: Entry
    let onFavorite: () -> Void
    let onOpen: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CardImage(names: entry.photos)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(entry.day.mediumText).foregroundStyle(palette.secondaryText)
                    if let mood = entry.mood { MoodChip(mood: mood, face: true) }
                    Spacer(minLength: 0)
                    CardHeart(isFavorite: entry.isFavorite, action: onFavorite)
                }
                if !entry.title.isBlank {
                    Text(entry.title).font(.section).lineLimit(2)
                }
                if !entry.content.isBlank {
                    Text(entry.content).foregroundStyle(palette.secondaryText).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .card(palette, outlined: true)
        .opensOnTap(onOpen)
    }
}

extension View {
    /// A card that opens when tapped, while buttons inside it keep their own taps.
    func opensOnTap(_ action: @escaping () -> Void) -> some View {
        contentShape(Rectangle())
            .onTapGesture(perform: action)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }
}
