import BeeKit
import CoreData
import UIKit

class MainCoordinator {
  private let container: SplitContainerViewController
  /// The main navigation stack: the whole screen, or the goal list column when the container is split.
  private var navigationController: UINavigationController { container.primary }
  /// The right column while split. Holds the open goal and the screens opened from it.
  private var detailNavigationController: UINavigationController { container.detail }
  private let currentUserManager: CurrentUserManager
  private let viewContext: NSManagedObjectContext
  private let versionManager: VersionManager
  private let goalManager: GoalManager
  private let healthStoreManager: HealthStoreManager
  private let requestManager: RequestManager
  private let sessionStartup: SessionStartup
  init(
    container: SplitContainerViewController,
    currentUserManager: CurrentUserManager,
    viewContext: NSManagedObjectContext,
    versionManager: VersionManager,
    goalManager: GoalManager,
    healthStoreManager: HealthStoreManager,
    requestManager: RequestManager,
  ) {
    self.container = container
    self.currentUserManager = currentUserManager
    self.viewContext = viewContext
    self.versionManager = versionManager
    self.goalManager = goalManager
    self.healthStoreManager = healthStoreManager
    self.requestManager = requestManager
    self.sessionStartup = SessionStartup(healthStoreManager: healthStoreManager)
    setUpNotifications()
    container.onSplitChange = { [weak self] isSplit in self?.splitChanged(isSplit) }
  }
  private func setUpNotifications() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleSignOut),
      name: CurrentUserManager.NotificationName.signedOut,
      object: nil,
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(openGoalFromNotification(_:)),
      name: GalleryViewController.NotificationName.openGoal,
      object: nil,
    )
  }
  func start() {
    for navigationController in [navigationController, detailNavigationController] {
      navigationController.navigationBar.isTranslucent = false
      navigationController.navigationBar.barStyle = .black
      navigationController.navigationBar.tintColor = .white
      // An opaque black bar whose background covers everything above the content, including the room iOS
      // leaves under the buttons when there's no status bar above them.
      let appearance = UINavigationBarAppearance()
      appearance.configureWithOpaqueBackground()
      appearance.backgroundColor = .black
      appearance.titleTextAttributes = [
        .foregroundColor: UIColor.white, .font: UIFont.beeminder.defaultFontPlain.withSize(20),
      ]
      appearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
      navigationController.navigationBar.standardAppearance = appearance
      navigationController.navigationBar.scrollEdgeAppearance = appearance
      navigationController.navigationBar.compactAppearance = appearance
      navigationController.navigationBar.compactScrollEdgeAppearance = appearance
    }
    if currentUserManager.signedIn(context: viewContext) { showGallery() } else { showSignIn() }
  }
  private func showGallery() {
    let galleryVC = GalleryViewController(
      currentUserManager: currentUserManager,
      viewContext: viewContext,
      versionManager: versionManager,
      goalManager: goalManager,
      requestManager: requestManager,
      coordinator: self,
    )
    navigationController.setNavigationBarHidden(false, animated: false)
    navigationController.setViewControllers([galleryVC], animated: false)
    detailNavigationController.setViewControllers([NoGoalSelectedViewController()], animated: false)
    container.allowsSplit = true
    sessionStartup.run()
  }
  func showGoal(_ goal: Goal) {
    let goalViewController = GoalViewController(
      goal: goal,
      healthStoreManager: healthStoreManager,
      goalManager: goalManager,
      requestManager: requestManager,
      currentUserManager: currentUserManager,
      viewContext: viewContext,
      coordinator: self,
    )
    if container.isSplit {
      detailNavigationController.setViewControllers([goalViewController], animated: false)
    } else {
      navigationController.pushViewController(goalViewController, animated: true)
    }
  }
  func showSettings() {
    let settingsVC = SettingsViewController(
      currentUserManager: currentUserManager,
      viewContext: viewContext,
      goalManager: goalManager,
      requestManager: requestManager,
      coordinator: self,
    )
    navigationController.pushViewController(settingsVC, animated: true)
  }
  func showSignIn() {
    let signInVC = SignInViewController(
      currentUserManager: currentUserManager,
      goalManager: goalManager,
      coordinator: self,
    )
    container.allowsSplit = false
    detailNavigationController.setViewControllers([], animated: false)
    navigationController.setNavigationBarHidden(true, animated: false)
    navigationController.setViewControllers([signInVC], animated: false)
  }
  /// Replaces the sign-in screen with the gallery, cross-fading over `revealDuration`.
  func completeSignIn(revealDuration: TimeInterval = 0.3) {
    let outgoingSignInView = navigationController.viewControllers.first?.view
    showGallery()
    guard let outgoingSignInView else { return }
    navigationController.view.addSubview(outgoingSignInView)
    UIView.animate(
      withDuration: revealDuration,
      delay: 0,
      options: .curveEaseInOut,
      animations: { outgoingSignInView.alpha = 0 },
      completion: { _ in outgoingSignInView.removeFromSuperview() },
    )
  }
  func showTimerForGoal(_ goal: Goal) {
    let controller = TimerViewController(goal: goal, requestManager: requestManager)
    controller.modalPresentationStyle = .fullScreen
    navigationController.present(controller, animated: true, completion: nil)
  }
  func showConfigureNotifications() {
    let controller = ConfigureNotificationsViewController(
      goalManager: goalManager,
      viewContext: viewContext,
      currentUserManager: currentUserManager,
      requestManager: requestManager,
      coordinator: self,
    )
    navigationController.pushViewController(controller, animated: true)
  }
  func showConfigureHealthKitIntegration() {
    let controller = HealthKitConfigViewController(
      goalManager: goalManager,
      viewContext: viewContext,
      healthStoreManager: ServiceLocator.healthStoreManager,
      requestManager: requestManager,
      coordinator: self,
    )
    navigationController.pushViewController(controller, animated: true)
  }
  func showReconfigureHealthKitForGoal(_ goal: Goal, from sender: UIViewController? = nil) {
    guard let metric = HealthKitConfig.metrics.first(where: { $0.databaseString == goal.healthKitMetric }) else {
      let alert = UIAlertController(
        title: "Unknown Metric",
        message: "Unable to find configuration for this Apple Health metric. The metric may no longer be supported.",
        preferredStyle: .alert,
      )
      alert.addAction(UIAlertAction(title: "OK", style: .default))
      navigationController(for: sender).present(alert, animated: true)
      return
    }
    let controller = ConfigureHKMetricViewController(
      goal: goal,
      metric: metric,
      healthStoreManager: healthStoreManager,
      requestManager: requestManager,
      goalManager: goalManager,
    )
    push(controller, from: sender)
  }
  func showAssociateHealthKitWithGoal(_ goal: Goal, from sender: UIViewController? = nil) {
    let chooseHKMetricViewController = ChooseHKMetricViewController(goal: goal, coordinator: self)
    push(chooseHKMetricViewController, from: sender)
  }
  func showConfigureNotificationsForGoal(_ goal: Goal, from sender: UIViewController? = nil) {
    let controller = EditGoalNotificationsViewController(
      goal: goal,
      currentUserManager: currentUserManager,
      requestManager: requestManager,
      goalManager: goalManager,
      viewContext: viewContext,
    )
    push(controller, from: sender)
  }
  func showGoalSettings(_ goal: Goal, from sender: UIViewController? = nil) {
    let controller = GoalSettingsViewController(
      goal: goal,
      currentUserManager: currentUserManager,
      requestManager: requestManager,
      goalManager: goalManager,
      coordinator: self,
    )
    push(controller, from: sender)
  }
  func showConfigureDefaultNotifications() {
    let controller = EditDefaultNotificationsViewController(
      currentUserManager: currentUserManager,
      requestManager: requestManager,
      goalManager: goalManager,
      viewContext: viewContext,
    )
    navigationController.pushViewController(controller, animated: true)
  }
  func showConfigureHKMetricForGoal(_ goal: Goal, _ metric: HealthKitMetric, from sender: UIViewController? = nil) {
    let controller = ConfigureHKMetricViewController(
      goal: goal,
      metric: metric,
      healthStoreManager: healthStoreManager,
      requestManager: requestManager,
    )
    push(controller, from: sender)
  }
  func showEditDatapointForGoal(goal: Goal, datapoint: DataPoint) {
    let editDatapointViewController = EditDatapointViewController(
      goal: goal,
      datapoint: datapoint,
      requestManager: self.requestManager,
      goalManager: self.goalManager,
    )

    let navigationController = UINavigationController(rootViewController: editDatapointViewController)
    navigationController.modalPresentationStyle = .formSheet
    self.navigationController.present(navigationController, animated: true, completion: nil)
  }
  func showLogs() {
    let controller = LogsViewController()
    navigationController.pushViewController(controller, animated: true)
  }
  /// The navigation stack `sender` is in, so a screen opens in the same column it was asked for from.
  private func navigationController(for sender: UIViewController?) -> UINavigationController {
    sender?.navigationController ?? navigationController
  }
  private func push(_ viewController: UIViewController, from sender: UIViewController?) {
    navigationController(for: sender).pushViewController(viewController, animated: true)
  }
  /// Moves the open goal (and anything opened from it) between the single stack and the right column.
  private func splitChanged(_ isSplit: Bool) {
    if isSplit {
      let stack = navigationController.viewControllers
      guard stack.count > 1, stack[1] is GoalViewController else { return }
      navigationController.setViewControllers([stack[0]], animated: false)
      detailNavigationController.setViewControllers(Array(stack[1...]), animated: false)
    } else {
      let goalStack = detailNavigationController.viewControllers
      guard goalStack.first is GoalViewController else { return }
      detailNavigationController.setViewControllers([NoGoalSelectedViewController()], animated: false)
      navigationController.setViewControllers(navigationController.viewControllers + goalStack, animated: false)
    }
  }
  @objc private func handleSignOut() {
    // A failed sign-in also posts signedOut; don't replace a sign-in screen that is already showing.
    if navigationController.viewControllers.first is SignInViewController { return }
    navigationController.dismiss(animated: false)
    start()
  }
  @objc private func openGoalFromNotification(_ notification: Notification) {
    var goalFromID: Goal? {
      guard let identifier = notification.userInfo?["identifier"] as? String else { return nil }
      guard let url = URL(string: identifier),
        let objectID = viewContext.persistentStoreCoordinator?.managedObjectID(forURIRepresentation: url)
      else { return nil }
      return viewContext.object(with: objectID) as? Goal
    }
    var goalFromSlug: Goal? {
      guard let slug = notification.userInfo?["slug"] as? String,
        let user = currentUserManager.user(context: viewContext)
      else { return nil }
      return user.goals.first { $0.slug == slug }
    }
    if let goal = goalFromID ?? goalFromSlug {
      navigationController.popToRootViewController(animated: false)
      showGoal(goal)
    }
  }
}
