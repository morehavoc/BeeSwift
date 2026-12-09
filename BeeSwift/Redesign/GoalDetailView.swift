// Part of BeeSwift. Copyright Beeminder

import BeeKit
import SafariServices
import SwiftUI

/// The redesigned goal page: status line, Beeminder's graph, recent datapoints, and entry.
/// Wide screens (the unfolded Duo's goal column) keep the entry form inline; phones pin an Add bar that opens it
/// as a sheet, except One tap goals, whose bar button adds straight away.
struct GoalDetailView: View {
  @ObservedObject var goal: Goal
  var openTimer: () -> Void
  var openSettings: () -> Void

  @Environment(\.horizontalSizeClass) private var sizeClass
  @State private var showingEntry = false
  @State private var style: EntryStyle = .oneTap
  @State private var toast: String?
  @State private var now = Date()
  @State private var commitment: GoalCommitment?
  @State private var editing: DataPoint?
  @State private var webPage: URL?
  @State private var refreshError: String?

  private var wide: Bool { sizeClass == .regular }
  /// Saves only what the user picks; the default stays a default, so it can follow the goal's data.
  private var pickedStyle: Binding<EntryStyle> {
    Binding(
      get: { style },
      set: {
        style = $0
        EntrySettings.setStyle($0, for: goal)
      },
    )
  }
  /// Won goals and Automatic only goals take no manual entry.
  private var takesEntry: Bool { !goal.hideDataEntry && style != .automatic }
  private var due: Date { GoalDeadline.dueDate(now: now, deadline: goal.deadline, safeBuf: goal.safeBuf) }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        header
        commitmentCard
        graph
        if wide && takesEntry {
          EntryForm(goal: goal, inline: true).padding(16).background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18),
          )
        }
        recent
      }.padding(.horizontal, 16).padding(.bottom, 24)
    }.background(Color(.systemGroupedBackground)).navigationTitle(goal.slug).navigationBarTitleDisplayMode(.inline)
      .refreshable { await refresh() }.safeAreaInset(edge: .bottom) { if !wide && takesEntry { addBar } }.toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
          if !goal.hideDataEntry {
            Button(action: openTimer) { Image(systemName: "timer") }.accessibilityLabel("Timer")
          }
          Menu {
            Picker("Entry style", selection: pickedStyle) {
              ForEach(EntrySettings.allowedStyles(for: goal)) { s in Label(s.title, systemImage: s.systemImage).tag(s) }
            }
            Button(action: openSettings) { Label("Goal settings", systemImage: "gearshape") }
            Section("bmndr.com/\(goal.owner.username)/\(goal.slug)") {
              ForEach(WebPage.allCases) { page in
                Button {
                  webPage = page.url(for: goal)
                } label: {
                  Label(page.title, systemImage: page.systemImage)
                }
              }
            }
          } label: {
            Image(systemName: "ellipsis")
          }.accessibilityLabel("More")
        }
      }.onAppear { style = EntrySettings.style(for: goal) }.sheet(isPresented: $showingEntry) {
        NavigationStack {
          ScrollView { EntryForm(goal: goal) { showingEntry = false }.padding() }.navigationTitle("Add to \(goal.slug)")
            .navigationBarTitleDisplayMode(.inline).toolbar {
              ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showingEntry = false } }
            }
        }.presentationDetents([.medium, .large])
      }.overlay(alignment: .bottom) {
        if let toast {
          Text(toast).font(.subheadline.weight(.medium)).padding(.horizontal, 18).frame(minHeight: 48).background(
            .thickMaterial,
            in: Capsule(),
          ).padding(.bottom, 90).transition(.opacity)
        }
      }.animation(.snappy, value: toast).sheet(item: $editing) { point in
        EditDatapointSheet(goal: goal, datapoint: point) { editing = nil }
      }.sheet(item: $webPage) { url in SafariView(url: url).ignoresSafeArea() }.alert(
        "Couldn't refresh",
        isPresented: Binding(get: { refreshError != nil }, set: { if !$0 { refreshError = nil } }),
      ) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(refreshError ?? "")
      }
  }

  /// Pull to refresh: autodata goals fetch new data first, like the old Refresh button.
  private func refresh() async {
    do {
      if goal.isDataProvidedAutomatically { try await ServiceLocator.refreshManager.refreshGoalAutodata(goal.objectID) }
      try await ServiceLocator.goalManager.refreshGoal(goal.objectID)
      commitment = await GoalCommitment.load(for: goal)
    } catch { refreshError = error.localizedDescription }
    now = Date()
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      if !goal.title.isEmpty { Text(goal.title).font(.subheadline).foregroundStyle(.secondary) }
      HStack(spacing: 6) {
        DueBadge(goal: goal, label: GoalDeadline.longLabel(due: due, now: now))
        if let countdown = GoalDeadline.countdown(due: due, now: now) {
          Text("· \(countdown)").foregroundStyle(.secondary)
        }
      }.font(.subheadline)
      if let due = goal.dueText(short: false) { Text(due).font(.footnote).foregroundStyle(.secondary) }
      if style == .automatic, let source = goal.humanizedAutodata {
        Label("Data comes from \(source)", systemImage: "arrow.triangle.2.circlepath").font(.footnote).foregroundStyle(
          .secondary
        )
      }
    }.padding(.top, 8)
  }

  /// The goal's commitment and pledge, so it's clear what was promised.
  private var commitmentCard: some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Commitment").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
        Text(commitment?.text ?? (goal.limSum.isEmpty ? "…" : goal.limSum)).font(.body.weight(.semibold))
        if let commitment { Text(commitment.typeName).font(.caption).foregroundStyle(.secondary) }
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 2) {
        Text("Pledge").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
        Text("$\(goal.pledge)").font(.body.weight(.semibold))
      }
    }.padding(14).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
      .accessibilityElement(children: .combine).task(id: goal.lastTouch) {
        commitment = await GoalCommitment.load(for: goal)
        style = EntrySettings.style(for: goal)  // the goal's type may rule some styles out
      }
  }

  private var graph: some View {
    AsyncImage(url: URL(string: goal.graphUrl.withCacheBuster(goal.lastTouch))) { image in
      image.resizable().scaledToFit()
        // Beeminder is still redrawing the graph after new data: the infinibee flies over it, as before.
        .overlay { if goal.queued { Color.white.opacity(0.7).overlay(InfinibeeView()) } }
    } placeholder: {
      Rectangle().fill(Color.white).aspectRatio(696.0 / 453.0, contentMode: .fit).overlay(InfinibeeView())
    }.clipShape(RoundedRectangle(cornerRadius: 14)).frame(maxWidth: .infinity).padding(8).background(
      Color.white,
      in: RoundedRectangle(cornerRadius: 18),
    ).accessibilityLabel("Graph for \(goal.slug). \(goal.safeSum)").safeAreaInset(edge: .bottom, spacing: 8) { deltas }
  }

  /// What's due each day from here, like the old deltas line: "+1 +1 +2".
  @ViewBuilder private var deltas: some View {
    let entries = goal.dueBy.sorted { $0.key < $1.key }.map(\.value.formattedDelta)
    if !entries.isEmpty {
      HStack(spacing: 6) {
        Text("Due by day").font(.caption).foregroundStyle(.secondary)
        ForEach(Array(entries.prefix(7).enumerated()), id: \.offset) { i, text in
          Text(text).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(
            i == 0 ? Color.orange : i == 1 ? Color.blue : i == 2 ? Color.green : Color.primary
          ).padding(.horizontal, 6).padding(.vertical, 3).background(
            Color(.tertiarySystemFill),
            in: RoundedRectangle(cornerRadius: 6),
          )
        }
      }.accessibilityElement(children: .combine).accessibilityLabel(
        "Due by day: " + entries.prefix(7).joined(separator: ", ")
      )
    }
  }

  private var recent: some View {
    let points = goal.recentData.filter { !$0.isDummy }.sorted { $0.daystamp > $1.daystamp }.prefix(5)
    return VStack(alignment: .leading, spacing: 0) {
      Text("Recent").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase).padding(
        .bottom,
        6,
      )
      ForEach(Array(points), id: \.objectID) { point in
        Button {
          editing = point
        } label: {
          recentRow(point)
        }.buttonStyle(.plain).disabled(goal.hideDataEntry).accessibilityHint(goal.hideDataEntry ? "" : "Edit")
        Divider()
      }
      if points.isEmpty { Text("No data yet").foregroundStyle(.secondary).padding(.vertical, 10) }
      Button {
        webPage = WebPage.data.url(for: goal)
      } label: {
        Label("All data", systemImage: "tablecells").font(.subheadline).frame(minHeight: 44)
      }
    }.padding(14).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
  }

  private func recentRow(_ point: DataPoint) -> some View {
    HStack {
      Text(dayLabel(point.daystamp)).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
      Text(point.comment).lineLimit(1)
      Spacer()
      Text(goal.hhmmFormat ? EntryFormat.hhmm(point.value.doubleValue) : EntryFormat.number(point.value.doubleValue))
        .fontWeight(.semibold)
      if !goal.hideDataEntry { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
    }.font(.subheadline).padding(.vertical, 10).contentShape(Rectangle())
  }

  private func dayLabel(_ day: Daystamp) -> String {
    let today = Daystamp(fromDate: Date(), deadline: goal.deadline)
    if day == today { return "Today" }
    if day == today - 1 { return "Yesterday" }
    var c = DateComponents()
    c.year = day.year
    c.month = day.month
    c.day = day.day
    let date = Calendar.current.date(from: c) ?? Date()
    return date.formatted(.dateTime.month(.abbreviated).day())
  }

  private var addBar: some View {
    HStack(spacing: 10) {
      if style == .oneTap {
        let amount = EntrySettings.amount(for: goal)
        Button {
          UIImpactFeedbackGenerator(style: .medium).impactOccurred()
          Task {
            do {
              try await DatapointActions.add(
                goal: goal,
                value: amount,
                day: DatapointActions.daystamp(for: goal, daysAgo: 0),
                comment: "",
              )
              flash("Added \(EntryFormat.number(amount))")
            } catch { flash("Couldn't add it") }
          }
        } label: {
          Text("+\(EntryFormat.number(amount))").font(.headline).frame(minWidth: 56, minHeight: 50)
        }.buttonStyle(.bordered).accessibilityLabel("Add \(EntryFormat.number(amount)) to \(goal.slug)")
      }
      Button {
        showingEntry = true
      } label: {
        Text("Add datapoint…").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
      }.buttonStyle(.borderedProminent)
    }.buttonBorderShape(.roundedRectangle(radius: 14)).padding(.horizontal, 16).padding(.vertical, 10).background(.bar)
  }

  private func flash(_ text: String) {
    toast = text
    Task {
      try? await Task.sleep(for: .seconds(2.5))
      if toast == text { toast = nil }
    }
  }
}

extension DataPoint: @retroactive Identifiable {}
extension URL: @retroactive Identifiable { public var id: String { absoluteString } }

/// The goal's pages on beeminder.com, signed in with the app's token (as in the old goal menu).
enum WebPage: CaseIterable, Identifiable {
  case commitment, stop, data, statistics, settings
  var id: Self { self }
  var title: String {
    switch self {
    case .commitment: "Commitment"
    case .stop: "Stop/Pause"
    case .data: "Data"
    case .statistics: "Statistics"
    case .settings: "Settings"
    }
  }
  var systemImage: String {
    switch self {
    case .commitment: "signature"
    case .stop: "pause.fill"
    case .data: "tablecells"
    case .statistics: "chart.bar.fill"
    case .settings: "gearshape.2"
    }
  }
  @MainActor func url(for goal: Goal) -> URL? {
    let user = goal.owner.username
    let page: URL =
      switch self {
      case .commitment: DeeplinkGenerator.generateDeepLinkToGoalCommitment(username: user, goalName: goal.slug)
      case .stop: DeeplinkGenerator.generateDeepLinkToGoalStop(username: user, goalName: goal.slug)
      case .data: DeeplinkGenerator.generateDeepLinkToGoalData(username: user, goalName: goal.slug)
      case .statistics: DeeplinkGenerator.generateDeepLinkToGoalStatistics(username: user, goalName: goal.slug)
      case .settings: DeeplinkGenerator.generateDeepLinkToGoalSettings(username: user, goalName: goal.slug)
      }
    guard let token = ServiceLocator.currentUserManager.accessToken else { return page }
    return DeeplinkGenerator.generateDeepLinkToUrl(accessToken: token, username: user, url: page)
  }
}

struct SafariView: UIViewControllerRepresentable {
  let url: URL
  func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
  func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
