// Part of BeeSwift. Copyright Beeminder

import BeeKit
import Foundation
import SwiftyJSON

/// What kind of goal this is and what it commits to, from the goal's JSON. Core Data doesn't store these, so they
/// are cached on the device (UserDefaults, per goal id) whenever the list or a goal page fetches them.
///
/// Beeminder's goal types map onto direction (`dir`: is the road going up or down), good side (`yaw`: is above
/// the road good, +1, or below, -1) and how data adds up (`kyoom`: datapoints are summed; `odom`: they're
/// odometer readings):
/// - Do More (hustler): dir +1, yaw +1, summed
/// - Odometer (biker): dir +1, yaw +1, readings that only go up
/// - Weight loss (fatloser): dir -1, yaw -1, readings
/// - Gain weight (gainer): dir +1, yaw +1, readings
/// - Inbox Fewer (inboxer): dir -1, yaw -1, readings
/// - Do Less (drinker): dir +1, yaw -1, summed
/// - Custom: any mix of the above
struct GoalCommitment: Codable, Equatable {
  var goalType: String = "hustler"
  var rate: Double
  var unit: String  // "d", "w", "m", "y", "h"
  var goalUnits: String
  var yaw: Int = 1
  var dir: Int = 1
  var kyoom: Bool = true
  var odom: Bool = false

  init?(json: JSON) {
    guard let unit = json["runits"].string else { return nil }
    self.rate = json["rate"].doubleValue
    self.unit = unit
    self.goalUnits = json["gunits"].stringValue
    self.goalType = json["goal_type"].string ?? "custom"
    self.yaw = json["yaw"].int ?? 1
    self.dir = json["dir"].int ?? 1
    let readingTypes = ["biker", "fatloser", "gainer", "inboxer"]
    self.kyoom = json["kyoom"].bool ?? !readingTypes.contains(goalType)
    self.odom = json["odom"].bool ?? false
  }

  init(
    rate: Double,
    unit: String,
    goalUnits: String,
    doLess: Bool = false,
    goalType: String = "hustler",
    dir: Int = 1,
    kyoom: Bool = true,
    odom: Bool = false,
  ) {
    self.rate = rate
    self.unit = unit
    self.goalUnits = goalUnits
    self.yaw = doLess ? -1 : 1
    self.goalType = goalType
    self.dir = dir
    self.kyoom = kyoom
    self.odom = odom
  }

  /// Each datapoint is a reading (a weight, an odometer, an inbox count), not an amount to add.
  var isReading: Bool { odom || !kyoom }
  /// Less is better: Do Less, or a road heading down.
  var lessIsBetter: Bool { yaw < 0 }

  private var period: String {
    switch unit {
    case "h": "hour"
    case "d": "day"
    case "w": "week"
    case "m": "month"
    case "y": "year"
    default: unit
    }
  }

  /// "At least 1 per day", "At most 2000 kcal per day", "Down 0.5 kg per week", "Up 10 miles per week"
  var text: String {
    let amount = EntryFormat.number((abs(rate) * 100).rounded() / 100)
    let units = goalUnits.isEmpty ? "" : " \(goalUnits)"
    let per = "\(amount)\(units) per \(period)"
    if rate == 0 { return isReading ? "Hold steady" : "Nothing required" }
    if isReading {
      // Readings move the road: say which way and by how much.
      return (rate < 0 ? "Down " : "Up ") + per
    }
    return (lessIsBetter ? "At most " : "At least ") + per
  }

  /// A plain name for the goal type, shown under the commitment.
  var typeName: String {
    switch goalType {
    case "hustler": "Do More"
    case "biker": "Odometer"
    case "fatloser": "Weight loss"
    case "gainer": "Gain weight"
    case "inboxer": "Inbox Fewer"
    case "drinker": "Do Less"
    default: "Custom"
    }
  }

  // MARK: Cache

  static func key(for goal: Goal) -> String { "goalMeta.\(goal.id)" }

  static func cached(for goal: Goal) -> GoalCommitment? {
    guard let data = UserDefaults.standard.data(forKey: key(for: goal)) else { return nil }
    return try? JSONDecoder().decode(GoalCommitment.self, from: data)
  }

  static func store(_ meta: GoalCommitment, goalID: String) {
    if let data = try? JSONEncoder().encode(meta) { UserDefaults.standard.set(data, forKey: "goalMeta.\(goalID)") }
  }

  /// Fetches one goal's JSON and caches its type and commitment.
  @MainActor static func load(for goal: Goal) async -> GoalCommitment? {
    guard
      let response = try? await ServiceLocator.requestManager.get(
        url: "api/v1/users/{username}/goals/\(goal.slug).json"
      )
    else { return cached(for: goal) }
    guard let meta = GoalCommitment(json: JSON(response)) else { return cached(for: goal) }
    store(meta, goalID: goal.id)
    return meta
  }

  /// Fetches every goal's JSON in one call and caches each one's type and commitment (for the list).
  @MainActor static func loadAll() async {
    guard
      let response = try? await ServiceLocator.requestManager.get(
        url: "api/v1/users/{username}/goals.json",
        parameters: ["emaciated": "true"],
      )
    else { return }
    for goal in JSON(response).arrayValue {
      if let id = goal["id"].string, let meta = GoalCommitment(json: goal) { store(meta, goalID: id) }
    }
  }
}

extension Goal {
  var meta: GoalCommitment? { GoalCommitment.cached(for: self) }

  /// What the deadline asks for, worded for the goal's type:
  /// "+1 due", "up to 3 more", "get down to 82.3", "reach 12,400".
  func dueText(short: Bool) -> String? {
    guard let entry = dueBy.sorted(by: { $0.key < $1.key }).first?.value else { return nil }
    let meta = self.meta
    if meta?.isReading == true {
      let total = entry.formattedTotal
      guard !total.isEmpty else { return nil }
      if meta?.dir ?? 1 < 0 { return short ? "≤ \(total)" : "Get down to \(total) by then" }
      return short ? "≥ \(total)" : "Reach \(total) by then"
    }
    if meta?.lessIsBetter == true {
      let room = entry.formattedDelta.hasPrefix("+") ? String(entry.formattedDelta.dropFirst()) : entry.formattedDelta
      return short ? "\(room) left" : "Up to \(room) more allowed by then"
    }
    guard entry.delta > 0 else { return nil }
    return short ? "\(entry.formattedDelta) due" : "\(entry.formattedDelta) due by then"
  }
}
