import SwiftUI

/// A month of days, with the memories of the chosen day underneath.
struct CalendarView: View {
    @Environment(JournalStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.palette) private var palette

    @State private var selected = Day.today
    /// 0 shows every mood.
    @State private var filter = 0

    var body: some View {
        let byDay = Dictionary(grouping: store.entries, by: \.day)
        let shown = (byDay[selected] ?? []).filter { $0.isMoment && (filter == 0 || $0.draft.mood == filter) }

        ScrollView {
            VStack(spacing: 16) {
                header
                MoodFilter(allLabel: "All moods", mood: $filter)
                monthCard(byDay)
                VStack(spacing: 10) {
                    HStack {
                        Text(selected.longText).font(.section)
                        Spacer()
                        Text(shown.count == 1 ? "1 memory" : "\(shown.count) memories")
                            .font(.label)
                            .foregroundStyle(palette.secondaryText)
                    }
                    if shown.isEmpty {
                        noMemory
                    } else {
                        ForEach(shown) { entry in
                            EntryCard(entry: entry) { router.open(entry) }
                        }
                        // A day can hold several memories.
                        addButton.buttonStyle(PrimaryButtonStyle(fill: palette.soft, ink: palette.text))
                    }
                }
                .padding(.horizontal, screenPadding)
            }
            .padding(.vertical, 16)
        }
        .page(palette)
        .statusBarBacking(palette.page)
        .sensoryFeedback(.selection, trigger: selected)
    }

    private var header: some View {
        HStack {
            Text("Your memories")
                .font(.screenTitle)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                router.push(.timeline)
            } label: {
                Label("Timeline", systemImage: "line.3.horizontal")
                    .font(.dm(14, .medium, relativeTo: .subheadline))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(palette.card, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, screenPadding)
    }

    private var addButton: some View {
        Button {
            router.write(on: selected, in: store)
        } label: {
            HStack(spacing: 8) {
                Icon("ic_plus", size: 18)
                Text("Add a moment")
            }
        }
    }

    private var noMemory: some View {
        VStack(spacing: 8) {
            Icon("ic_sprout", size: 20)
                .frame(width: 40, height: 40)
                .background(palette.linen, in: Circle())
                .accessibilityHidden(true)
            Text("No memory recorded on this day yet.")
                .font(.footnoteText)
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.center)
            addButton
                .buttonStyle(PrimaryButtonStyle(fill: palette.soft, ink: palette.text))
                .fixedSize()
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .card(palette)
    }

    // MARK: - Month

    private func show(_ month: YearMonth) {
        selected = month.day(min(selected.dayOfMonth, month.length))
    }

    private func dot(_ day: Day, _ byDay: [Day: [Entry]]) -> Color? {
        let items = byDay[day] ?? []
        let mood = filter != 0
            ? (items.contains { $0.draft.mood == filter } ? Mood(value: filter) : nil)
            : items.lazy.compactMap(\.mood).first
        // A memory without a feeling still gets a dot.
        return mood?.dotColor ?? (filter == 0 && items.contains(where: \.isMoment) ? palette.line : nil)
    }

    private func monthCard(_ byDay: [Day: [Entry]]) -> some View {
        // The month on show is always the one the chosen day is in.
        let month = YearMonth(selected)
        let today = store.today
        let first = localeFirstWeekday
        let blanks = (month.firstDay.weekday - first + 7) % 7
        // The years worth jumping to: all the journal covers, and a few ahead for planning.
        let years = byDay.keys.map(\.year)
        let firstYear = min(today.year, years.min() ?? today.year)
        let lastYear = max(today.year + 5, years.max() ?? today.year)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        // 5 January 1970 was a Monday.
        let weekdays = (0..<7).map { Day(epoch: 4 + first - 1 + $0) }

        return VStack(spacing: 4) {
            HStack {
                CircleButton(fill: palette.linen) { show(month.adding(months: -1)) } label: {
                    Chevron(forward: false)
                }
                .accessibilityLabel("Previous month")
                Spacer()
                Menu {
                    ForEach((firstYear...lastYear).reversed(), id: \.self) { year in
                        Button(String(year)) { show(YearMonth(year: year, month: month.month)) }
                    }
                } label: {
                    Text(month.firstDay.monthAndYear)
                        .font(.section)
                        .foregroundStyle(palette.text)
                }
                .accessibilityHint("Choose year")
                Spacer()
                CircleButton(fill: palette.linen) { show(month.adding(months: 1)) } label: {
                    Chevron(forward: true)
                }
                .accessibilityLabel("Next month")
            }
            HStack(spacing: 0) {
                ForEach(weekdays, id: \.self) { day in
                    Text(day.shortWeekdayName)
                        .font(.label)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 8)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(0..<(blanks + month.length), id: \.self) { index in
                    if index < blanks {
                        Color.clear.frame(height: 40)
                    } else {
                        let day = month.day(index - blanks + 1)
                        dayCell(day, today: today, mark: dot(day, byDay))
                    }
                }
            }
        }
        .padding(12)
        .card(palette, radius: 24)
        .padding(.horizontal, screenPadding)
    }

    private func dayCell(_ day: Day, today: Day, mark: Color?) -> some View {
        let chosen = day == selected
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button {
            selected = day
        } label: {
            ZStack(alignment: .bottom) {
                Text("\(day.dayOfMonth)")
                    .foregroundStyle(chosen ? palette.onAccent : palette.text)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let mark {
                    Circle().fill(mark).frame(width: 5, height: 5).padding(.bottom, 4)
                }
            }
            .frame(width: 36, height: 40)
            .background(chosen ? palette.accent : .clear, in: shape)
            .overlay { if day == today && !chosen { shape.strokeBorder(palette.line) } }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mark == nil ? day.dayAndMonth : "\(day.dayAndMonth), has a mark")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A memory in the calendar's day list.
private struct EntryCard: View {
    let entry: Entry
    let onOpen: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            CardImage(names: entry.photos, width: 96, corner: 12)
            VStack(alignment: .leading, spacing: 4) {
                if let mood = entry.mood { MoodChip(mood: mood) }
                if !entry.title.isBlank { Text(entry.title).font(.section) }
                if !entry.content.isBlank {
                    Text(entry.content).foregroundStyle(palette.secondaryText).lineLimit(2)
                }
                if !entry.tags.isEmpty {
                    Text(entry.tags.map { "#\($0)" }.joined(separator: " "))
                        .font(.label)
                        .foregroundStyle(palette.accent)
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
