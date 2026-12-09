// Part of BeeSwift. Copyright Beeminder

import BeeKit
import Foundation

/// How a goal takes data. Chosen per goal and stored on this device only.
enum EntryStyle: String, CaseIterable, Identifiable {
  /// The list's button adds a fixed amount straight away, with Undo.
  case oneTap
  /// A sheet with buttons for amounts the user picks.
  case quickAmounts
  /// A sheet with a number keypad.
  case typeNumber
  /// A sheet that takes h:mm.
  case time
  /// Data arrives from elsewhere (Apple Health, an integration); no add button.
  case automatic

  var id: String { rawValue }

  var title: String {
    switch self {
    case .oneTap: "One tap"
    case .quickAmounts: "Quick amounts"
    case .typeNumber: "Type a number"
    case .time: "Time (h:mm)"
    case .automatic: "Automatic only"
    }
  }

  var detail: String {
    switch self {
    case .oneTap: "The list's button adds the amount straight away, with Undo."
    case .quickAmounts: "Pick from amount buttons."
    case .typeNumber: "Opens a number keypad. Decimals are fine."
    case .time: "Type 1:30; it's saved as 1.5."
    case .automatic: "Data comes from Apple Health or another source."
    }
  }

  var systemImage: String {
    switch self {
    case .oneTap: "hand.tap"
    case .quickAmounts: "square.grid.2x2"
    case .typeNumber: "number"
    case .time: "clock"
    case .automatic: "arrow.triangle.2.circlepath"
    }
  }
}

/// Reads and writes each goal's entry style and one-tap amount (UserDefaults, keyed by goal id).
enum EntrySettings {
  private static let defaults = UserDefaults.standard

  static func styleKey(for goal: Goal) -> String { "entryStyle.\(goal.id)" }

  static func style(for goal: Goal) -> EntryStyle { resolve(defaults.string(forKey: styleKey(for: goal)), for: goal) }

  /// A stored choice if it still suits the goal, otherwise the default.
  static func resolve(_ raw: String?, for goal: Goal) -> EntryStyle {
    if let raw, let style = EntryStyle(rawValue: raw), allowedStyles(for: goal).contains(style) { return style }
    return defaultStyle(for: goal)
  }

  /// Styles that make sense for the goal. Readings (weight, odometer, inbox count) are typed values, so adding a
  /// fixed amount with one tap or quick amounts isn't offered.
  static func allowedStyles(for goal: Goal) -> [EntryStyle] {
    if goal.meta?.isReading == true { return [.typeNumber, .time, .automatic] }
    return EntryStyle.allCases
  }

  static func setStyle(_ style: EntryStyle, for goal: Goal) {
    defaults.set(style.rawValue, forKey: styleKey(for: goal))
  }

  static func amount(for goal: Goal) -> Double {
    let stored = defaults.double(forKey: "entryAmount.\(goal.id)")
    return stored == 0 ? 1 : stored
  }

  static func setAmount(_ amount: Double, for goal: Goal) { defaults.set(amount, forKey: "entryAmount.\(goal.id)") }

  static func quickAmounts(for goal: Goal) -> [Double] {
    let stored = defaults.array(forKey: "entryQuick.\(goal.id)") as? [Double]
    if let stored, !stored.isEmpty { return stored }
    return goal.hhmmFormat ? [0.25, 0.5, 1] : [1, 2, 5]
  }

  /// A starting point picked from the goal itself, so most goals never need setting.
  static func defaultStyle(for goal: Goal) -> EntryStyle {
    if goal.isDataProvidedAutomatically { return .automatic }
    if goal.hhmmFormat { return .time }
    if let meta = goal.meta {
      // Readings are typed. Do Less goals log what was consumed, so they're typed too unless every recent
      // entry was 1 (e.g. one coffee at a time).
      if meta.isReading { return .typeNumber }
    }
    let values = goal.recentData.filter { !$0.isDummy && !$0.isInitial }.map { $0.value.doubleValue }
    // Count goals (every recent value is 1) get one tap; anything else, such as a weight, gets typed.
    if !values.isEmpty, values.allSatisfy({ $0 == 1 }) { return .oneTap }
    return values.isEmpty ? .oneTap : .typeNumber
  }
}

enum EntryFormat {
  /// "1", "0.5", "82.4"
  static func number(_ value: Double) -> String {
    value == value.rounded() ? String(Int(value)) : String(format: "%g", value)
  }

  /// "1:30" for 1.5
  static func hhmm(_ hours: Double) -> String {
    let totalMinutes = Int((hours * 60).rounded())
    return String(format: "%d:%02d", totalMinutes / 60, totalMinutes % 60)
  }

  /// Parses "1:30", "0:45" or "1.5" into hours.
  static func parseTime(_ text: String) -> Double? {
    let parts = text.split(separator: ":", omittingEmptySubsequences: false)
    if parts.count == 2, let h = Double(parts[0].isEmpty ? "0" : parts[0]), let m = Double(parts[1]), m < 60 {
      return h + m / 60
    }
    return Double(text)
  }
}
