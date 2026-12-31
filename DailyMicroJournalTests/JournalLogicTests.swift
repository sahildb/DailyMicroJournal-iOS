import XCTest
@testable import DailyMicroJournal

/// The rules the Android app's `ExampleUnitTest` checks, and the date type they stand on.
final class JournalLogicTests: XCTestCase {
    private func days(_ epochs: Int...) -> Set<Day> { Set(epochs.map(Day.init(epoch:))) }

    func testCurrentStreakSurvivesUntilTheDayIsOver() {
        XCTAssertEqual(currentStreak(days(8, 9, 10), today: Day(epoch: 10)), 3)
        XCTAssertEqual(currentStreak(days(8, 9), today: Day(epoch: 10)), 2)
        XCTAssertEqual(currentStreak(days(7, 8), today: Day(epoch: 10)), 0)
        XCTAssertEqual(currentStreak([], today: Day(epoch: 10)), 0)
    }

    func testLongestStreakFindsTheLongestRun() {
        XCTAssertEqual(longestStreak(days(1, 2, 5, 6, 7, 9)), 3)
        XCTAssertEqual(longestStreak([]), 0)
    }

    func testFromThisDayFindsTheSameDateInAnEarlierYear() {
        let today = Day(year: 2026, month: 12, day: 28)
        let lastYear = Day(year: 2025, month: 12, day: 28)
        let written = [today, today - 1, lastYear, Day(year: 2024, month: 12, day: 28)]
        XCTAssertEqual(fromThisDay(written, today: today) { $0 }, lastYear)
        XCTAssertNil(fromThisDay(Array(written.prefix(2)), today: today) { $0 })
    }

    func testWeekOfRunsFromMondayToSunday() {
        let monday = Day(year: 2026, month: 12, day: 28)
        for offset in 0...6 {
            XCTAssertEqual(weekOf(monday + offset), monday...(monday + 6))
        }
        XCTAssertEqual(weekOf(monday - 1), (monday - 7)...(monday - 1))
    }

    func testDaysAreTheSameNumbersAsAndroids() {
        XCTAssertEqual(Day(year: 1970, month: 1, day: 1).epoch, 0)
        XCTAssertEqual(Day(year: 2024, month: 10, day: 4).epoch, 20_000)
        XCTAssertEqual(Day(year: 2026, month: 12, day: 31).weekday, 4)
        // Every day for a few centuries, leap years and the turn of 1970 included.
        for epoch in stride(from: -90_000, through: 90_000, by: 1) {
            let parts = Day(epoch: epoch).parts
            XCTAssertEqual(Day(year: parts.year, month: parts.month, day: parts.day).epoch, epoch)
        }
    }

    func testMonthsAddAcrossYears() {
        XCTAssertEqual(YearMonth(year: 2026, month: 12).adding(months: 1), YearMonth(year: 2027, month: 1))
        XCTAssertEqual(YearMonth(year: 2026, month: 1).adding(months: -1), YearMonth(year: 2025, month: 12))
        XCTAssertEqual(YearMonth(year: 2028, month: 2).length, 29)
    }

    func testSpokenWordsAreAddedAfterTheText() {
        XCTAssertEqual(addWords("", "Hello"), "Hello")
        XCTAssertEqual(addWords("Hello", "How are you"), "Hello How are you")
        XCTAssertEqual(addWords("Hello ", "How are you"), "Hello How are you")
        XCTAssertEqual(addWords("Hello\n", "How are you"), "Hello\nHow are you")
        XCTAssertEqual(addWords("Hello", ""), "Hello")
    }

    func testARecogniserThatStartsAfreshAfterAPauseKeepsEveryWord() {
        var transcript = Transcript()
        transcript.hear("Had a lovely", endsSegment: false)
        transcript.hear("Had a lovely walk.", endsSegment: true)
        transcript.hear("Then tea", endsSegment: false)
        XCTAssertEqual(transcript.text, "Had a lovely walk. Then tea")
    }

    func testARecogniserThatCarriesWordsAlongDoesNotRepeatThem() {
        var transcript = Transcript()
        transcript.hear("Had a walk.", endsSegment: true)
        transcript.hear("Had a walk. Then tea", endsSegment: false)
        XCTAssertEqual(transcript.text, "Had a walk. Then tea")
        transcript.hear("Had a walk. Then tea.", endsSegment: true)
        transcript.hear("Had a walk. Then tea.", endsSegment: true)
        XCTAssertEqual(transcript.text, "Had a walk. Then tea.")
    }

    // MARK: - Reminder

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute,
                                      second: second))!
    }

    func testReminderStillComesTodayWhenItsTimeIsSecondsAway() {
        let quarterToFour = 15 * 60 + 45
        XCTAssertEqual(Reminder.next(after: at(30, 15, 44, 2), minutes: quarterToFour, calendar: utc), at(30, 15, 45))
        XCTAssertEqual(Reminder.next(after: at(30, 15, 45), minutes: quarterToFour, calendar: utc), at(31, 15, 45))
        XCTAssertEqual(Reminder.next(after: at(30, 16, 0), minutes: quarterToFour, calendar: utc), at(31, 15, 45))
    }

    func testRemindersSkipDaysThatAlreadyHaveAMoment() {
        let written: Set<Day> = [Day(year: 2026, month: 12, day: 28), Day(year: 2026, month: 12, day: 30)]
        let coming = Reminder.upcoming(after: at(28, 8, 0), minutes: 21 * 60, skipping: written, count: 3,
                                       calendar: utc)
        XCTAssertEqual(coming, [at(29, 21, 0), at(31, 21, 0), at(32, 21, 0)])
    }

    // MARK: - Crop

    private func assertRect(_ rect: CGRect, _ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat,
                            file: StaticString = #filePath, line: UInt = #line) {
        for (actual, expected) in [(rect.minX, left), (rect.minY, top), (rect.maxX, right), (rect.maxY, bottom)] {
            XCTAssertEqual(actual, expected, accuracy: 0.0001, "\(rect)", file: file, line: line)
        }
    }

    func testCropBoxIsHeldByACornerASideOrItsMiddle() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)
        XCTAssertEqual(gripAt(box, CGPoint(x: 90, y: 110), reach: 30),
                       Grip(left: true, top: true, right: false, bottom: false))
        XCTAssertEqual(gripAt(box, CGPoint(x: 510, y: 250), reach: 30),
                       Grip(left: false, top: false, right: true, bottom: false))
        XCTAssertEqual(gripAt(box, CGPoint(x: 300, y: 250), reach: 30), .wholeBox)
        XCTAssertNil(gripAt(box, CGPoint(x: 600, y: 250), reach: 30))
    }

    func testCropBoxStaysInThePhotoAndKeepsASize() {
        let frame = CGRect(x: 0, y: 0, width: 600, height: 600)
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)
        assertRect(box.dragged(.wholeBox, by: CGPoint(x: 900, y: -900), frame: frame, least: 50), 200, 0, 600, 300)
        let topLeft = Grip(left: true, top: true, right: false, bottom: false)
        assertRect(box.dragged(topLeft, by: CGPoint(x: 900, y: 900), frame: frame, least: 50), 450, 350, 500, 400)
        assertRect(box.dragged(topLeft, by: CGPoint(x: -900, y: -900), frame: frame, least: 50), 0, 0, 500, 400)
    }

    func testZoomingKeepsLessOfThePhotoAroundTheSameSpot() {
        let zoomed = CropState().zoomed(by: 2, around: CGPoint(x: 0.5, y: 0.5))
        assertRect(zoomed.part, 0.25, 0.25, 0.75, 0.75)
        XCTAssertEqual(zoomed.zoomed(by: 0.1, around: CGPoint(x: 0.9, y: 0.1)), CropState())
    }

    func testZoomedPhotoCanBeMovedUntilItsEdgeReachesTheBox() {
        let full = CropState().zoomed(by: 2, around: CGPoint(x: 0.5, y: 0.5))
        assertRect(full.moved(by: CGPoint(x: 9, y: 9)).part, 0, 0, 0.5, 0.5)
        assertRect(full.moved(by: CGPoint(x: -9, y: -9)).part, 0.5, 0.5, 1, 1)
        // A small box in the middle still reaches the photo's own edge.
        let small = CropState(box: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
            .zoomed(by: 2, around: CGPoint(x: 0.5, y: 0.5))
        assertRect(small.moved(by: CGPoint(x: 9, y: 9)).part, 0, 0, 0.25, 0.25)
        assertRect(small.moved(by: CGPoint(x: -9, y: -9)).part, 0.75, 0.75, 1, 1)
    }

    // MARK: - Entries

    func testADayWithOnlyAMoodIsNotAMoment() {
        XCTAssertTrue(Draft(mood: 3).isMoodOnly)
        XCTAssertFalse(Draft(title: "A walk", mood: 3).isMoodOnly)
        XCTAssertFalse(Draft().isMoodOnly)
        XCTAssertTrue(Draft(title: "  ", content: "\n").isEmpty)
    }

    func testAPromptLeavesWrittenWordsAlone() {
        let day = Day(epoch: 20_000)
        XCTAssertEqual(Prompt.gratitude.apply(to: Draft(), on: day).title, "Three little things")
        XCTAssertEqual(Prompt.question.apply(to: Draft(), on: day).title,
                       Prompt.question.apply(to: Draft(), on: day + 7).title)
        let written = Draft(content: "Mine")
        XCTAssertEqual(Prompt.question.apply(to: written, on: day), written)
    }
}
