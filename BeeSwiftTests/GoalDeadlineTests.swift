// Part of BeeSwift. Copyright Beeminder

import XCTest

@testable import BeeSwift

final class GoalDeadlineTests: XCTestCase {
  private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = .current  // Daystamp uses the system time zone
    return c
  }()

  /// Saturday Nov 28 2026, 1:26 pm local time.
  private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 13, minute: 26))! }

  private func due(_ deadline: Int, _ safeBuf: Int) -> Date {
    GoalDeadline.dueDate(now: now, deadline: deadline, safeBuf: safeBuf, calendar: calendar)
  }
  private func label(_ deadline: Int, _ safeBuf: Int) -> String {
    GoalDeadline.shortLabel(due: due(deadline, safeBuf), now: now, calendar: calendar)
  }

  func testMidnightDeadlines() {
    XCTAssertEqual(label(0, 0), "Tonight")
    XCTAssertEqual(label(0, 1), "Tomorrow")
    XCTAssertEqual(label(0, 2), "Mon")
    XCTAssertEqual(label(0, 5), "Thu")
    XCTAssertEqual(label(0, 8), "Dec 6")
  }

  func testEarlyDeadline() {
    // 5 pm, before the deadline today
    XCTAssertEqual(label(-7 * 3600, 0), "Today 5 pm")
    XCTAssertEqual(label(-7 * 3600, 2), "Mon 5 pm")
  }

  func testEarlyDeadlineAfterItPassed() {
    // 9 am deadline, now 1:26 pm: today's Beeminder day already ends tomorrow at 9 am
    XCTAssertEqual(label(-15 * 3600, 0), "Tomorrow 9 am")
  }

  func testNightOwlDeadline() {
    // 3 am deadline: the Beeminder day that started Saturday ends Sunday 3 am
    XCTAssertEqual(label(3 * 3600, 0), "Tomorrow 3 am")
    XCTAssertEqual(label(3 * 3600, 1), "Mon 3 am")
  }

  func testHalfHourTime() { XCTAssertEqual(label(-(6 * 3600 + 1800), 0), "Today 5:30 pm") }

  func testCountdown() {
    XCTAssertEqual(GoalDeadline.countdown(due: due(-7 * 3600, 0), now: now), "3 h 34 m left")
    XCTAssertNil(GoalDeadline.countdown(due: due(0, 2), now: now))
  }

  func testLongLabel() {
    XCTAssertEqual(GoalDeadline.longLabel(due: due(0, 0), now: now, calendar: calendar), "Due tonight")
    XCTAssertEqual(GoalDeadline.longLabel(due: due(3 * 3600, 0), now: now, calendar: calendar), "Due Tomorrow 3 am")
  }
}

final class GoalCommitmentTests: XCTestCase {
  func testText() {
    XCTAssertEqual(GoalCommitment(rate: 1, unit: "d", goalUnits: "", doLess: false).text, "At least 1 per day")
    XCTAssertEqual(
      GoalCommitment(rate: 3.5, unit: "w", goalUnits: "hours", doLess: false).text,
      "At least 3.5 hours per week",
    )
    XCTAssertEqual(
      GoalCommitment(rate: 2000, unit: "d", goalUnits: "kcal", doLess: true).text,
      "At most 2000 kcal per day",
    )
  }
}
