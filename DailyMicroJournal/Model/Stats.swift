import Foundation

/// The days from Monday to Sunday of the week `today` is in.
func weekOf(_ today: Day) -> ClosedRange<Day> {
    let monday = today.previousOrSame(weekday: 1)
    return monday...(monday + 6)
}

/// Consecutive days with an entry, ending today. A missing today does not break the streak yet.
func currentStreak(_ days: Set<Day>, today: Day) -> Int {
    var day = days.contains(today) ? today : today - 1
    var count = 0
    while days.contains(day) {
        count += 1
        day = day - 1
    }
    return count
}

func longestStreak(_ days: Set<Day>) -> Int {
    var longest = 0
    for start in days where !days.contains(start - 1) {
        var count = 1
        while days.contains(start + count) { count += 1 }
        longest = max(longest, count)
    }
    return longest
}

/// The first of `items` written on this date in an earlier year. Pass them newest first.
func fromThisDay<T>(_ items: [T], today: Day, day: (T) -> Day) -> T? {
    let now = today.parts
    return items.first {
        let date = day($0).parts
        return date.year < now.year && date.month == now.month && date.day == now.day
    }
}
