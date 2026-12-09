// Part of BeeSwift. Copyright Beeminder

import UIKit

/// Hosts the app's navigation stack. On a large iPhone screen (such as a foldable iPhone opened up) it shows the
/// goal list and the open goal side by side; everywhere else the single navigation stack fills the screen as before.
///
/// The container only lays out the two columns and reports when the layout changes; `MainCoordinator` decides
/// which view controllers live in which column.
final class SplitContainerViewController: UIViewController {
  /// The app's main navigation stack: the whole screen, or the left column when split.
  let primary: UINavigationController
  /// The right column's navigation stack, used only while split.
  let detail = UINavigationController()
  /// Called after the layout switches between one column and two.
  var onSplitChange: ((_ isSplit: Bool) -> Void)?
  /// Whether two columns may be shown at all (not while signed out, for example).
  var allowsSplit = false { didSet { if allowsSplit != oldValue { view.setNeedsLayout() } } }
  private(set) var isSplit = false

  /// Width of the goal list column. A single goal card is at least 320 points wide.
  static let primaryColumnWidth: CGFloat = 360
  /// The screen must be at least this wide and tall before the goal list and goal sit side by side.
  /// The height check keeps large iPhones in landscape on the single column layout.
  static let minimumSplitSize = CGSize(width: 700, height: 600)

  private let separator = UIView()

  init(primary: UINavigationController) {
    self.primary = primary
    super.init(nibName: nil, bundle: nil)
  }
  @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    addChild(primary)
    view.addSubview(primary.view)
    primary.didMove(toParent: self)

    addChild(detail)
    view.addSubview(detail.view)
    detail.didMove(toParent: self)
    detail.view.isHidden = true

    separator.backgroundColor = .separator
    separator.isHidden = true
    view.addSubview(separator)
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let wantsSplit = allowsSplit && Self.canSplit(size: view.bounds.size, traits: traitCollection)
    let changed = wantsSplit != isSplit
    isSplit = wantsSplit
    if changed {
      // The goal list column is phone-sized: let it lay out as it would on a phone.
      if isSplit {
        primary.traitOverrides.horizontalSizeClass = .compact
      } else {
        primary.traitOverrides.remove(UITraitHorizontalSizeClass.self)
      }
    }
    layoutColumns()
    // Rearranging the columns' view controllers waits until this layout pass is done.
    if changed { DispatchQueue.main.async { self.onSplitChange?(self.isSplit) } }
  }

  static func canSplit(size: CGSize, traits: UITraitCollection) -> Bool {
    traits.userInterfaceIdiom == .phone && size.width >= minimumSplitSize.width
      && size.height >= minimumSplitSize.height
  }

  private func layoutColumns() {
    let bounds = view.bounds
    guard isSplit else {
      primary.view.frame = bounds
      detail.view.isHidden = true
      separator.isHidden = true
      return
    }
    // The left edge's safe area (if any) belongs to the left column; the right column starts after it.
    let leftWidth = Self.primaryColumnWidth + view.safeAreaInsets.left
    let hairline = 1 / max(traitCollection.displayScale, 1)
    primary.view.frame = CGRect(x: 0, y: 0, width: leftWidth, height: bounds.height)
    separator.frame = CGRect(x: leftWidth, y: 0, width: hairline, height: bounds.height)
    detail.view.frame = CGRect(
      x: leftWidth + hairline,
      y: 0,
      width: bounds.width - leftWidth - hairline,
      height: bounds.height,
    )
    detail.view.isHidden = false
    separator.isHidden = false
  }

  override var childForStatusBarStyle: UIViewController? { primary }
  override var childForStatusBarHidden: UIViewController? { primary }
  override var childForHomeIndicatorAutoHidden: UIViewController? { primary }
}

/// What the right column shows before a goal is chosen.
final class NoGoalSelectedViewController: UIViewController {
  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    let label = UILabel()
    label.text = "Choose a goal"
    label.font = UIFont.preferredFont(forTextStyle: .title3)
    label.textColor = .secondaryLabel
    label.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(label)
    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
  }
}
