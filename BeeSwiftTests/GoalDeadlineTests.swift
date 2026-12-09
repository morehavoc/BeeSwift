// Part of BeeSwift. Copyright Beeminder

import SwiftyJSON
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
  private func meta(_ json: [String: Any]) -> GoalCommitment { GoalCommitment(json: JSON(json))! }

  func testDoMore() {
    let m = meta(["goal_type": "hustler", "rate": 1, "runits": "d", "gunits": "", "yaw": 1, "dir": 1, "kyoom": true])
    XCTAssertEqual(m.text, "At least 1 per day")
    XCTAssertFalse(m.isReading)
    XCTAssertEqual(m.typeName, "Do More")
  }

  func testDoLess() {
    let m = meta([
      "goal_type": "drinker", "rate": 2000, "runits": "d", "gunits": "kcal", "yaw": -1, "dir": 1, "kyoom": true,
    ])
    XCTAssertEqual(m.text, "At most 2000 kcal per day")
    XCTAssertTrue(m.lessIsBetter)
    XCTAssertFalse(m.isReading)
  }

  func testWeightLoss() {
    let m = meta([
      "goal_type": "fatloser", "rate": -0.5, "runits": "w", "gunits": "kg", "yaw": -1, "dir": -1, "kyoom": false,
    ])
    XCTAssertEqual(m.text, "Down 0.5 kg per week")
    XCTAssertTrue(m.isReading)
    XCTAssertEqual(m.typeName, "Weight loss")
  }

  func testGainWeight() {
    let m = meta([
      "goal_type": "gainer", "rate": 0.25, "runits": "w", "gunits": "kg", "yaw": 1, "dir": 1, "kyoom": false,
    ])
    XCTAssertEqual(m.text, "Up 0.25 kg per week")
    XCTAssertTrue(m.isReading)
  }

  func testOdometer() {
    let m = meta([
      "goal_type": "biker", "rate": 10, "runits": "w", "gunits": "miles", "yaw": 1, "dir": 1, "kyoom": false,
      "odom": true,
    ])
    XCTAssertEqual(m.text, "Up 10 miles per week")
    XCTAssertTrue(m.isReading)
    XCTAssertEqual(m.typeName, "Odometer")
  }

  func testInboxFewer() {
    let m = meta([
      "goal_type": "inboxer", "rate": -5, "runits": "d", "gunits": "emails", "yaw": -1, "dir": -1, "kyoom": false,
    ])
    XCTAssertEqual(m.text, "Down 5 emails per day")
    XCTAssertTrue(m.isReading)
  }

  func testCustomAndFlat() {
    let flat = meta(["goal_type": "custom", "rate": 0, "runits": "d", "gunits": "", "yaw": 1, "dir": 1, "kyoom": true])
    XCTAssertEqual(flat.text, "Nothing required")
    XCTAssertEqual(flat.typeName, "Custom")
    let missingKyoom = meta(["goal_type": "fatloser", "rate": -1, "runits": "m", "gunits": "lb"])
    XCTAssertTrue(missingKyoom.isReading, "weight goals are readings even if kyoom is missing")
  }

  func testCacheRoundTrip() throws {
    let m = meta(["goal_type": "biker", "rate": 3, "runits": "d", "gunits": "km", "odom": true])
    let data = try JSONEncoder().encode(m)
    XCTAssertEqual(try JSONDecoder().decode(GoalCommitment.self, from: data), m)
  }
}
