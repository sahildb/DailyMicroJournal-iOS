import Charts
import SwiftUI

/// One bar of the trend chart. `average` is nil when no mood was picked in that time.
private struct Trend: Identifiable {
    let id: Int
    let label: String
    let name: String
    let average: Double?
}

private func average(_ entries: [Entry]) -> Double? {
    let moods = entries.compactMap(\.draft.mood)
    return moods.isEmpty ? nil : Double(moods.reduce(0, +)) / Double(moods.count)
}

private func dayCount(_ days: Int) -> String { days == 1 ? "1 day" : "\(days) days" }

struct InsightsView: View {
    @Environment(JournalStore.self) private var store
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    @State private var period = 0
    @State private var monthly = false

    var body: some View {
        let today = store.today
        // Entries written ahead for a later day are not history yet.
        let entries = store.entries.filter { $0.day <= today }
        let weekStart = today.previousOrSame(weekday: localeFirstWeekday)
        let starts = [weekStart, YearMonth(today).firstDay, Day(year: today.year, month: 1, day: 1)]
        // The period applies to the mood ring. The totals and streaks cover the whole journal.
        let moods = entries.filter { $0.day >= starts[period] }.compactMap(\.mood)
        let moments = entries.filter(\.isMoment)
        let days = Set(moments.map(\.day))
        let rated = entries.filter { $0.mood != nil }
        let months = (0...5).reversed().map { YearMonth(today).adding(months: -$0) }
        let perMonth = Dictionary(grouping: moments) { YearMonth($0.day) }.mapValues(\.count)

        ScrollView {
            VStack(spacing: 16) {
                header(today.year)
                Picker("Period", selection: $period) {
                    Text("This week").tag(0)
                    Text("Month").tag(1)
                    Text(String(today.year)).tag(2)
                }
                .pickerStyle(.segmented)

                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        statTile("Total memories", "\(moments.count)")
                        statTile("Current streak", dayCount(currentStreak(days, today: today)), color: palette.accent)
                    }
                    GridRow {
                        statTile("Best streak", dayCount(longestStreak(days)))
                        statTile("Journaling days", "\(days.count)")
                    }
                }

                section("Mood distribution") {
                    if moods.isEmpty {
                        Text("Pick a mood to see it here.")
                    } else {
                        distribution(moods)
                    }
                }
                section("Mood trends") {
                    Segments(options: ["Weekly", "Monthly"], selected: monthly ? 1 : 0) { monthly = $0 == 1 }
                } content: {
                    trendChart(trends(rated: rated, weekStart: weekStart, months: months))
                }
                section("Monthly writing activity") {
                    activityChart(months.map { ($0.firstDay.shortMonthName, perMonth[$0] ?? 0) })
                }
                // A pattern drawn from only a few days would be noise.
                if rated.count >= 7, let best = bestWeekday(rated) {
                    section("Your pattern") {
                        Text("Your mood tends to be highest on \(best)s.")
                    }
                }
            }
            .padding(.horizontal, screenPadding)
            .padding(.vertical, 16)
        }
        .page(palette)
        .statusBarBacking(palette.page)
    }

    private func header(_ year: Int) -> some View {
        HStack(spacing: 12) {
            Text("Your little world")
                .font(.screenTitle)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                period = 2
            } label: {
                Text("\(String(year)) Recap")
                    .font(.dm(14, .medium, relativeTo: .subheadline))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(palette.soft, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func statTile(_ label: String, _ value: String, color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(label).font(.label).foregroundStyle(palette.secondaryText)
            Text(value).font(.largeHeading).foregroundStyle(color ?? palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(palette)
        .accessibilityElement(children: .combine)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        section(title, action: { EmptyView() }, content: content)
    }

    /// A card under its title, with `action` on the title's line.
    private func section(_ title: String, @ViewBuilder action: () -> some View,
                         @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title).font(.section).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                action()
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(palette)
    }

    /// The same colours as the ring around a mood on Home.
    private func color(_ mood: Mood) -> Color { mood.tones(dark: colorScheme == .dark).border }

    /// A ring split by mood, with the share of each beside it.
    private func distribution(_ moods: [Mood]) -> some View {
        let counts: [Mood: Int] = moods.reduce(into: [:]) { counts, mood in counts[mood, default: 0] += 1 }
        return HStack(spacing: 24) {
            ring(counts)
            VStack(spacing: 6) {
                ForEach(Mood.allCases) { mood in
                    legend(mood, percent: percent(counts[mood] ?? 0, of: moods.count))
                }
            }
        }
    }

    private func ring(_ counts: [Mood: Int]) -> some View {
        Chart(Mood.allCases) { mood in
            SectorMark(angle: .value("Entries", counts[mood] ?? 0), innerRadius: .ratio(0.72))
                .foregroundStyle(color(mood))
        }
        .frame(width: 100, height: 100)
        .accessibilityHidden(true)
    }

    private func percent(_ part: Int, of whole: Int) -> Int {
        Int((100 * Double(part) / Double(whole)).rounded())
    }

    private func legend(_ mood: Mood, percent: Int) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color(mood)).frame(width: 8, height: 8)
            Text(mood.label)
            Spacer()
            Text("\(percent)%")
        }
        .font(.footnoteText)
        .accessibilityElement(children: .combine)
    }

    private func trends(rated: [Entry], weekStart: Day, months: [YearMonth]) -> [Trend] {
        if monthly {
            let byMonth = Dictionary(grouping: rated) { YearMonth($0.day) }
            return months.enumerated().map { index, month in
                Trend(id: index, label: month.firstDay.shortMonthName, name: month.firstDay.monthName,
                      average: average(byMonth[month] ?? []))
            }
        }
        let byDay = Dictionary(grouping: rated, by: \.day)
        return (0..<7).map { offset in
            let day = weekStart + offset
            return Trend(id: offset, label: day.weekdayLetter, name: day.weekdayName,
                         average: average(byDay[day] ?? []))
        }
    }

    private func bar(_ share: Double, _ color: Color) -> some View {
        Color.clear
            .frame(width: 28, height: 72)
            .overlay(alignment: .bottom) {
                UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8)
                    .fill(color)
                    .frame(height: 72 * share)
            }
    }

    /// A bar per day or month, taller and coloured by the average mood.
    private func trendChart(_ trends: [Trend]) -> some View {
        HStack(spacing: 8) {
            ForEach(trends) { trend in
                let mood = trend.average.flatMap { Mood(value: Int($0.rounded())) }
                VStack(spacing: 6) {
                    bar(mood == nil ? 0 : (trend.average ?? 0) / 5, mood.map(color) ?? .clear)
                    Text(trend.label).font(.tiny)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(trend.name): \(mood?.label ?? "no mood")")
            }
        }
    }

    /// The number of memories written in each month.
    private func activityChart(_ months: [(label: String, count: Int)]) -> some View {
        let most = max(months.map(\.count).max() ?? 0, 1)
        return HStack(spacing: 8) {
            ForEach(Array(months.enumerated()), id: \.offset) { _, month in
                VStack(spacing: 6) {
                    Text("\(month.count)").font(.tiny)
                    bar(Double(month.count) / Double(most), palette.line)
                    Text(month.label).font(.tiny)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func bestWeekday(_ rated: [Entry]) -> String? {
        // In the order met, so that a tie always goes the same way.
        var order: [Int] = []
        var byWeekday: [Int: [Entry]] = [:]
        for entry in rated {
            if byWeekday[entry.day.weekday] == nil { order.append(entry.day.weekday) }
            byWeekday[entry.day.weekday, default: []].append(entry)
        }
        let best = order.max { (average(byWeekday[$0]!) ?? 0) < (average(byWeekday[$1]!) ?? 0) }
        return best.flatMap { byWeekday[$0]?.first?.day.weekdayName }
    }
}

/// A small pill with one choice picked out, as on Android.
private struct Segments: View {
    let options: [String]
    let selected: Int
    let onSelect: (Int) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                Button {
                    onSelect(index)
                } label: {
                    Text(option)
                        .font(.dm(14, .medium, relativeTo: .subheadline))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(index == selected ? palette.card : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(index == selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(palette.linen, in: Capsule())
        .fixedSize()
        // Larger than this, it would leave the title no room.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}
