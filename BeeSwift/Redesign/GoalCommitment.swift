// Part of BeeSwift. Copyright Beeminder

import BeeKit
import Foundation
import SwiftyJSON

/// The goal's commitment ("at least 1 per day", "at most 2000 kcal per day"), read from the goal's JSON.
/// The rate isn't stored in Core Data, so the goal page fetches it when it opens.
struct GoalCommitment: Equatable {
  let rate: Double
  let unit: String  // "d", "w", "m", "y", "h"
  let goalUnits: String
  let doLess: Bool

  init?(json: JSON) {
    guard let rate = json["rate"].double, let unit = json["runits"].string else { return nil }
    self.rate = rate
    self.unit = unit
    self.goalUnits = json["gunits"].stringValue
    self.doLess = json["yaw"].intValue < 0
  }

  init(rate: Double, unit: String, goalUnits: String, doLess: Bool) {
    self.rate = rate
    self.unit = unit
    self.goalUnits = goalUnits
    self.doLess = doLess
  }

  /// "At least 1 per day", "At most 2000 kcal per day", "At least 3.5 hours per week"
  var text: String {
    let period =
      switch unit {
      case "h": "hour"
      case "d": "day"
      case "w": "week"
      case "m": "month"
      case "y": "year"
      default: unit
      }
    let amount = EntryFormat.number((rate * 100).rounded() / 100)
    let units = goalUnits.isEmpty ? "" : " \(goalUnits)"
    return "\(doLess ? "At most" : "At least") \(amount)\(units) per \(period)"
  }

  @MainActor static func load(for goal: Goal) async -> GoalCommitment? {
    guard
      let response = try? await ServiceLocator.requestManager.get(
        url: "api/v1/users/{username}/goals/\(goal.slug).json"
      )
    else { return nil }
    return GoalCommitment(json: JSON(response))
  }
}
