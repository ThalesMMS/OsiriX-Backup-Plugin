import XCTest
@testable import OsiriXBackupPlugin

final class CronExpressionTests: XCTestCase {
    private var originalTimeZone: TimeZone!
    private let fixedTimeZone = TimeZone(secondsFromGMT: 0)!

    override func setUp() {
        super.setUp()
        originalTimeZone = NSTimeZone.default
        NSTimeZone.default = fixedTimeZone
    }

    override func tearDown() {
        NSTimeZone.default = originalTimeZone
        originalTimeZone = nil
        super.tearDown()
    }

    func testInitRejectsMalformedExpressions() {
        XCTAssertNil(CronExpression(expression: "0 2 * *"))
        XCTAssertNil(CronExpression(expression: "0 24 * * *"))
        XCTAssertNil(CronExpression(expression: "0 a * * *"))
        XCTAssertNil(CronExpression(expression: "0 2 * * 7"))
    }

    func testNextDateReturnsNextMatchingMinuteForDailySchedule() {
        let calendar = fixedCalendar()
        let reference = calendar.date(from: DateComponents(
            timeZone: fixedTimeZone,
            year: 2026,
            month: 4,
            day: 16,
            hour: 1,
            minute: 58,
            second: 30
        ))!

        let next = CronExpression(expression: "0 2 * * *")?.nextDate(after: reference)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: next ?? .distantPast)

        XCTAssertNotNil(next)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 4)
        XCTAssertEqual(components.day, 16)
        XCTAssertEqual(components.hour, 2)
        XCTAssertEqual(components.minute, 0)
        XCTAssertEqual(components.second, 0)
    }

    func testNextDateHonorsWeekdayLists() {
        let calendar = fixedCalendar()
        let reference = calendar.date(from: DateComponents(
            timeZone: fixedTimeZone,
            year: 2026,
            month: 4,
            day: 14,
            hour: 4,
            minute: 0
        ))!

        let next = CronExpression(expression: "0 3 * * 1,3,5")?.nextDate(after: reference)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: next ?? .distantPast)

        XCTAssertNotNil(next)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 4)
        XCTAssertEqual(components.day, 15)
        XCTAssertEqual(components.hour, 3)
        XCTAssertEqual(components.minute, 0)
        XCTAssertEqual(components.weekday, 4)
    }

    func testNextDateMatchesEitherRestrictedDayOrWeekday() {
        let calendar = fixedCalendar()
        let reference = calendar.date(from: DateComponents(
            timeZone: fixedTimeZone,
            year: 2026,
            month: 4,
            day: 12,
            hour: 3,
            minute: 0
        ))!

        let next = CronExpression(expression: "0 2 20 * 1")?.nextDate(after: reference)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: next ?? .distantPast)

        XCTAssertNotNil(next)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 4)
        XCTAssertEqual(components.day, 13)
        XCTAssertEqual(components.hour, 2)
        XCTAssertEqual(components.minute, 0)
        XCTAssertEqual(components.weekday, 2)
    }

    func testCronFieldParsesRangesAndLists() {
        let field = CronField("1,3-5", range: 0...6)

        XCTAssertNotNil(field)
        XCTAssertTrue(field?.matches(1) == true)
        XCTAssertTrue(field?.matches(3) == true)
        XCTAssertTrue(field?.matches(5) == true)
        XCTAssertFalse(field?.matches(2) == true)
        XCTAssertFalse(field?.matches(6) == true)
    }

    func testNextDateNormalizesSeconds() {
        // Even when seconds are non-zero on the reference date, the result
        // should land on a whole-minute boundary (seconds == 0).
        let calendar = fixedCalendar()
        let reference = calendar.date(from: DateComponents(
            timeZone: fixedTimeZone,
            year: 2026,
            month: 1,
            day: 1,
            hour: 0,
            minute: 59,
            second: 45
        ))!

        let next = CronExpression(expression: "0 1 * * *")?.nextDate(after: reference)
        XCTAssertNotNil(next)
        if let next {
            let components = calendar.dateComponents([.hour, .minute, .second], from: next)
            XCTAssertEqual(components.hour, 1)
            XCTAssertEqual(components.minute, 0)
            XCTAssertEqual(components.second, 0)
        }
    }

    func testSimpleFactoryCreatesWildcardDayMonthWeekday() {
        let expr = CronExpression.simple(hour: 3, minute: 15)
        // Should find a date in the next 24 hours
        let now = Date()
        let next = expr.nextDate(after: now)
        XCTAssertNotNil(next)
        if let next {
            let calendar = fixedCalendar()
            let components = calendar.dateComponents([.hour, .minute], from: next)
            XCTAssertEqual(components.minute, 15)
            XCTAssertEqual(components.hour, 3)
        }
    }

    func testCronFieldMatchesWildcardForAllValues() {
        let field = CronField("*", range: 0...59)
        XCTAssertNotNil(field)
        for value in [0, 10, 30, 59] {
            XCTAssertTrue(field?.matches(value) == true)
        }
    }

    func testCronFieldRejectsOutOfRangeRange() {
        // end < start
        XCTAssertNil(CronField("5-3", range: 0...59))
    }

    func testCronFieldRejectsValueOutsideRange() {
        // Value 60 is outside 0...59
        XCTAssertNil(CronField("60", range: 0...59))
    }

    func testCronFieldDoesNotMatchOutsideItsRange() {
        let field = CronField("1,2,3", range: 0...6)
        XCTAssertFalse(field?.matches(7) == true)
        XCTAssertFalse(field?.matches(-1) == true)
    }

    private func fixedCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = fixedTimeZone
        return calendar
    }
}
