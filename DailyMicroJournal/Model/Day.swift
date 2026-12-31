import Foundation

/// A calendar date without a time, kept as days since 1 January 1970. The Android app and backup
/// files use the same number.
struct Day: Hashable, Codable, Strideable {
    var epoch: Int

    init(epoch: Int) {
        self.epoch = epoch
    }

    init(year: Int, month: Int, day: Int) {
        // Howard Hinnant's days_from_civil: the Gregorian calendar, counted from March.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * ((month + 9) % 12) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        epoch = era * 146_097 + dayOfEra - 719_468
    }

    /// The date [date] falls on where the phone is.
    init(_ date: Date, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    static var today: Day { Day(Date()) }

    /// The years 1 to 9999. Anything outside is not a date a journal could hold.
    static let supported = Day(year: 1, month: 1, day: 1)...Day(year: 9999, month: 12, day: 31)

    var parts: (year: Int, month: Int, day: Int) {
        let z = epoch + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let marchMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * marchMonth + 2) / 5 + 1
        let month = marchMonth < 10 ? marchMonth + 3 : marchMonth - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }

    var year: Int { parts.year }
    var month: Int { parts.month }
    var dayOfMonth: Int { parts.day }

    /// 1 is Monday and 7 is Sunday. 1 January 1970 was a Thursday.
    var weekday: Int { ((epoch + 3) % 7 + 7) % 7 + 1 }

    /// The latest day up to this one that is the given weekday.
    func previousOrSame(weekday target: Int) -> Day {
        self - ((weekday - target + 7) % 7)
    }

    func advanced(by days: Int) -> Day { Day(epoch: epoch + days) }
    func distance(to other: Day) -> Int { other.epoch - epoch }

    static func + (day: Day, days: Int) -> Day { day.advanced(by: days) }
    static func - (day: Day, days: Int) -> Day { day.advanced(by: -days) }
}

// MARK: - Formatting

extension Day {
    /// Midnight UTC. Only for formatting, which is done in UTC too.
    var date: Date { Date(timeIntervalSince1970: Double(epoch) * 86_400) }

    private static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func formatted(_ style: Date.FormatStyle.DateStyle) -> String {
        date.formatted(Date.FormatStyle(date: style, time: .omitted, locale: .current,
                                        calendar: Self.gregorian, timeZone: .gmt))
    }

    private var style: Date.FormatStyle {
        Date.FormatStyle(locale: .current, calendar: Self.gregorian, timeZone: .gmt)
    }

    var fullText: String { formatted(.complete) }
    var longText: String { formatted(.long) }
    var mediumText: String { formatted(.abbreviated) }
    var weekdayName: String { date.formatted(style.weekday(.wide)) }
    var weekdayLetter: String { date.formatted(style.weekday(.narrow)) }
    var shortWeekdayName: String { date.formatted(style.weekday(.abbreviated)) }
    var dayAndMonth: String { date.formatted(style.day().month(.wide)) }
    var monthAndYear: String { date.formatted(style.month(.wide).year()) }
    var shortMonthName: String { date.formatted(style.month(.abbreviated)) }
    var monthName: String { date.formatted(style.month(.wide)) }
}

/// The first day of the week where the phone is, numbered as `Day.weekday`.
var localeFirstWeekday: Int {
    let first = Calendar.current.firstWeekday  // 1 is Sunday.
    return first == 1 ? 7 : first - 1
}

struct YearMonth: Hashable {
    var year: Int
    var month: Int

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    init(_ day: Day) {
        let parts = day.parts
        self.init(year: parts.year, month: parts.month)
    }

    func adding(months: Int) -> YearMonth {
        let total = year * 12 + (month - 1) + months
        return YearMonth(year: total / 12, month: total % 12 + 1)
    }

    var firstDay: Day { Day(year: year, month: month, day: 1) }
    var length: Int { adding(months: 1).firstDay.epoch - firstDay.epoch }
    func day(_ number: Int) -> Day { firstDay + (number - 1) }
}
