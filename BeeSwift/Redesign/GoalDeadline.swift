// Part of BeeSwift. Copyright Beeminder

import BeeKit
import Foundation

/// When a goal is next due, and how to say it.
///
/// A goal's deadline is an offset in seconds from midnight: negative for an earlier time (5 pm is -25200),
/// positive for a time after midnight (3 am is 10800). Labels name the real calendar day the deadline falls on
/// and show the time unless it's midnight: "Today 5 pm", "Sun 3 am", "Tonight", "Tue", "Dec 6".
enum GoalDeadline {
  /// The moment the goal derails if nothing is entered, given its safety buffer in days.
  static func dueDate(now: Date, deadline: Int, safeBuf: Int, calendar: Calendar = .current) -> Date {
    let today = Daystamp(fromDate: now, deadline: deadline)
    let dueDay = today + max(safeBuf, 0)
    // The day ends at the deadline offset from the following midnight.
    let next = dueDay + 1
    return calendar.date(from: DateComponents(year: next.year, month: next.month, day: next.day, second: deadline))!
  }

  /// Short label for list rows: "Tonight", "Today 5 pm", "Tomorrow", "Sun 3 am", "Mon 9 am", "Tue", "Dec 6".
  static func shortLabel(due: Date, now: Date, calendar: Calendar = .current) -> String {
    let midnight = isMidnight(due, calendar: calendar)
    // A midnight deadline belongs to the day before it.
    let day = midnight ? due.addingTimeInterval(-1) : due
    let days =
      calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: day)).day ?? 0
    let time = midnight ? nil : timeString(due, calendar: calendar)
    let dayName: String
    switch days {
    case ..<1: dayName = midnight ? "Tonight" : "Today"
    case 1: dayName = "Tomorrow"
    case 2...5: dayName = format(day, "EEE", calendar: calendar)
    default: dayName = format(day, "MMM d", calendar: calendar)
    }
    if let time { return "\(dayName) \(time)" }
    return dayName
  }

  /// Longer label for the goal page: "Due Sun 3:00 am", "Due tonight", "Due Tue Dec 1".
  static func longLabel(due: Date, now: Date, calendar: Calendar = .current) -> String {
    let short = shortLabel(due: due, now: now, calendar: calendar)
    return "Due " + (short == "Tonight" ? "tonight" : short)
  }

  /// "3 h 34 m left" when less than a day is left; nil otherwise.
  static func countdown(due: Date, now: Date) -> String? {
    let seconds = Int(due.timeIntervalSince(now))
    guard seconds < 24 * 3600 else { return nil }
    if seconds <= 0 { return "now" }
    let h = seconds / 3600
    let m = (seconds % 3600) / 60
    return h > 0 ? "\(h) h \(m) m left" : "\(m) m left"
  }

  private static func isMidnight(_ date: Date, calendar: Calendar) -> Bool {
    let c = calendar.dateComponents([.hour, .minute, .second], from: date)
    return c.hour == 0 && c.minute == 0 && c.second == 0
  }

  private static func timeString(_ date: Date, calendar: Calendar) -> String {
    let minute = calendar.component(.minute, from: date)
    return format(date, minute == 0 ? "h a" : "h:mm a", calendar: calendar).lowercased()
  }

  private static func format(_ date: Date, _ pattern: String, calendar: Calendar) -> String {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = pattern
    return formatter.string(from: date)
  }
}

extension Goal {
  var dueDate: Date { GoalDeadline.dueDate(now: Date(), deadline: deadline, safeBuf: safeBuf) }

  /// What's needed by the deadline, e.g. "+1", from Beeminder's due-by table.
  var amountDue: String? { dueBy.sorted { $0.key < $1.key }.first { $0.value.delta > 0 }?.value.formattedDelta }
}
