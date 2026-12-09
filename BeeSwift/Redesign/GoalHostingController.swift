// Part of BeeSwift. Copyright Beeminder

import BeeKit
import SwiftUI

/// Hosts the redesigned goal page in the app's navigation stack.
final class GoalHostingController: UIHostingController<AnyView> {
  let goal: Goal

  init(goal: Goal, coordinator: MainCoordinator) {
    self.goal = goal
    weak var weakSelf: UIViewController?
    let view = GoalDetailView(
      goal: goal,
      openTimer: { [weak coordinator] in coordinator?.showTimerForGoal(goal) },
      openSettings: { [weak coordinator] in coordinator?.showGoalSettings(goal, from: weakSelf) },
    )
    super.init(rootView: AnyView(view))
    weakSelf = self
    navigationItem.largeTitleDisplayMode = .never
  }

  @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
