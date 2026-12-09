// Part of BeeSwift. Copyright Beeminder

import SwiftUI

/// The infinibee: the app's own waiting animation (BeeLemniscateView, the bee flying a figure-eight, the same
/// loop as the sign-in screen's flight), for SwiftUI screens in place of a spinner.
struct InfinibeeView: UIViewRepresentable {
  func makeUIView(context: Context) -> BeeLemniscateView {
    let view = BeeLemniscateView()
    view.backgroundColor = .clear
    view.isHidden = false  // starts the scene
    view.isAccessibilityElement = true
    view.accessibilityLabel = "Loading"
    view.accessibilityTraits = .updatesFrequently
    return view
  }

  func updateUIView(_ view: BeeLemniscateView, context: Context) {}

  static func dismantleUIView(_ view: BeeLemniscateView, coordinator: ()) { view.isHidden = true }
}
