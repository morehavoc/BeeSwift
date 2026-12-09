// Part of BeeSwift. Copyright Beeminder

import BeeKit
import CoreData
import Foundation
import OSLog
import SwiftyJSON

/// Adds and removes datapoints for the redesigned screens, then refreshes the goal.
@MainActor enum DatapointActions {
  private static let logger = Logger(subsystem: "com.beeminder.beeminder", category: "DatapointActions")

  /// The Beeminder day a datapoint goes on: today, or a number of days back, in the goal's own day.
  static func daystamp(for goal: Goal, daysAgo: Int) -> Daystamp {
    Daystamp(fromDate: Date(), deadline: goal.deadline) - daysAgo
  }

  /// Posts a datapoint and returns its id (for Undo).
  @discardableResult static func add(goal: Goal, value: Double, day: Daystamp, comment: String) async throws -> String?
  {
    let date = String(format: "%04d %02d %02d", day.year, day.month, day.day)
    let cleanComment = comment.replacingOccurrences(of: "\"", with: "'")
    let urtext = "\(date) \(EntryFormat.number(value)) \"\(cleanComment)\""
    let response = try await ServiceLocator.requestManager.addDatapoint(
      urtext: urtext,
      slug: goal.slug,
      requestId: UUID().uuidString,
    )
    await refresh(goal)
    return response.map { JSON($0)["id"].string } ?? nil
  }

  static func delete(goal: Goal, datapointID: String) async throws {
    _ = try await ServiceLocator.requestManager.delete(
      url: "api/v1/users/{username}/goals/\(goal.slug)/datapoints/\(datapointID).json"
    )
    await refresh(goal)
  }

  static func refresh(_ goal: Goal) async {
    do { try await ServiceLocator.goalManager.refreshGoal(goal.objectID) } catch {
      logger.error("Refreshing \(goal.slug, privacy: .public) failed: \(error)")
    }
  }
}
