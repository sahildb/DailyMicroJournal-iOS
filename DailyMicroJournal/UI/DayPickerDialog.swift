import SwiftUI

/// Choosing a date, laid out like the Android app's dialog: the chosen date on top, then a month to
/// pick from.
struct DayPickerDialog: View {
    let onPick: (Day) -> Void
    let onClose: () -> Void
    @Environment(\.palette) private var palette
    @State private var selected: Day
    /// The month on show.
    @State private var month: YearMonth
    @State private var choosingYear = false
    @State private var shown = false

    private let years: ClosedRange<Int>

    init(day: Day, onPick: @escaping (Day) -> Void, onClose: @escaping () -> Void) {
        self.onPick = onPick
        self.onClose = onClose
        _selected = State(initialValue: day)
        _month = State(initialValue: YearMonth(day))
        // The same years as on Android, and the memory's own should it lie outside them.
        years = min(1900, day.year)...max(2100, day.year)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.8).ignoresSafeArea()
            GeometryReader { space in
                // Scrolls where the screen is too short for the whole dialog, as in landscape.
                ScrollView {
                    dialog
                        // A tap on the dialog stays there; one beside it closes, as on Android.
                        .onTapGesture {}
                        .frame(maxWidth: .infinity, minHeight: space.size.height)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onClose)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .scrollIndicators(.hidden)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .font(.bodyText)
        .foregroundStyle(palette.text)
        .opacity(shown ? 1 : 0)
        .presentationBackground(.clear)
        .accessibilityAction(.escape, onClose)
        .onAppear { withAnimation(.easeOut(duration: 0.2)) { shown = true } }
    }

    private var dialog: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Select date")
                .font(.label)
                .foregroundStyle(palette.secondaryText)
                .padding(.top, 20)
                .padding(.horizontal, 24)
            Text(selected.mediumText)
                .font(.dm(30, relativeTo: .title))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
                .frame(minHeight: 44)
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 8)
            palette.edge.frame(height: 1)
            calendar
            HStack(spacing: 4) {
                Spacer()
                textButton("Cancel", action: onClose)
                textButton("OK") {
                    onPick(selected)
                    onClose()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .card(palette, radius: 28)
        .frame(maxWidth: 360)
        .padding(20)
    }

    // MARK: - Calendar

    private var calendar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    choosingYear.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Text(month.firstDay.monthAndYear).font(.action)
                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.system(size: 9))
                            .rotationEffect(.degrees(choosingYear ? 180 : 0))
                    }
                    .foregroundStyle(palette.secondaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Choose year")
                Spacer()
                if !choosingYear {
                    iconButton("Previous month", action: { show(month.adding(months: -1)) }) {
                        Chevron(forward: false)
                    }
                    iconButton("Next month", action: { show(month.adding(months: 1)) }) {
                        Chevron(forward: true)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            // The list of years takes the month's place, at the same height.
            monthGrid
                .opacity(choosingYear ? 0 : 1)
                .accessibilityHidden(choosingYear)
                .overlay { if choosingYear { yearList } }
        }
    }

    private var monthGrid: some View {
        let first = localeFirstWeekday
        let blanks = (month.firstDay.weekday - first + 7) % 7
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        // 5 January 1970 was a Monday.
        let weekdays = (0..<7).map { Day(epoch: 4 + first - 1 + $0) }

        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(weekdays, id: \.self) { day in
                    Text(day.weekdayLetter)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .accessibilityHidden(true)
                }
            }
            LazyVGrid(columns: columns, spacing: 0) {
                // Always six weeks, so that the buttons below do not move from month to month.
                ForEach(0..<42, id: \.self) { index in
                    let number = index - blanks + 1
                    if number >= 1 && number <= month.length {
                        cell(month.day(number))
                    } else {
                        Color.clear.frame(height: 46)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        // Swiping turns the month too.
        .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
            let across = drag.translation.width
            guard abs(across) > abs(drag.translation.height) else { return }
            show(month.adding(months: across < 0 ? 1 : -1))
        })
    }

    private func cell(_ day: Day) -> some View {
        let chosen = day == selected
        let today = day == Day.today
        return Button {
            selected = day
        } label: {
            Text("\(day.dayOfMonth)")
                .foregroundStyle(chosen ? palette.onAccent : today ? palette.accent : palette.text)
                .frame(width: 40, height: 40)
                .background(chosen ? palette.accent : .clear, in: Circle())
                .overlay { if today && !chosen { Circle().strokeBorder(palette.accent) } }
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.longText)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var yearList: some View {
        ScrollViewReader { list in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                    ForEach(years, id: \.self) { year in
                        let chosen = year == month.year
                        Button {
                            choose(year: year)
                        } label: {
                            Text(String(year))
                                .foregroundStyle(chosen ? palette.onAccent : palette.text)
                                .frame(width: 76, height: 40)
                                .background(chosen ? palette.accent : .clear, in: Capsule())
                                .overlay {
                                    if year == Day.today.year && !chosen {
                                        Capsule().strokeBorder(palette.accent)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                        .id(year)
                    }
                }
                .padding(12)
            }
            .onAppear { list.scrollTo(month.year, anchor: .center) }
        }
    }

    private func show(_ next: YearMonth) {
        if years.contains(next.year) { month = next }
    }

    /// The chosen date goes along to the year, as on Android, so that OK keeps what the top shows.
    private func choose(year: Int) {
        let next = YearMonth(year: year, month: month.month)
        if year != month.year { selected = next.day(min(selected.dayOfMonth, next.length)) }
        month = next
        choosingYear = false
    }

    // MARK: - Buttons

    private func iconButton(_ label: String, action: @escaping () -> Void,
                            @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            icon().frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.action)
                .foregroundStyle(palette.accent)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
