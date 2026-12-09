// Part of BeeSwift. Copyright Beeminder

import BeeKit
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

  private var wide: Bool { sizeClass == .regular }
  private var due: Date { GoalDeadline.dueDate(now: now, deadline: goal.deadline, safeBuf: goal.safeBuf) }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        header
        commitmentCard
        graph
        if wide && style != .automatic {
          EntryForm(goal: goal, inline: true).padding(16).background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18),
          )
        }
        recent
      }.padding(.horizontal, 16).padding(.bottom, 24)
    }.background(Color(.systemGroupedBackground)).navigationTitle(goal.slug).navigationBarTitleDisplayMode(.inline)
      .refreshable { await DatapointActions.refresh(goal) }.safeAreaInset(edge: .bottom) {
        if !wide && style != .automatic { addBar }
      }.toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
          Button(action: openTimer) { Image(systemName: "timer") }.accessibilityLabel("Timer")
          Menu {
            Picker("Entry style", selection: $style) {
              ForEach(EntryStyle.allCases) { s in Label(s.title, systemImage: s.systemImage).tag(s) }
            }
            Button(action: openSettings) { Label("Goal settings", systemImage: "gearshape") }
            if let url = URL(string: "https://www.beeminder.com/\(goal.owner.username)/\(goal.slug)") {
              Link(destination: url) { Label("Open on beeminder.com", systemImage: "safari") }
            }
          } label: {
            Image(systemName: "ellipsis")
          }.accessibilityLabel("More")
        }
      }.onAppear { style = EntrySettings.style(for: goal) }.onChange(of: style) { _, new in
        EntrySettings.setStyle(new, for: goal)
      }.sheet(isPresented: $showingEntry) {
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
      }.animation(.snappy, value: toast)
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
      if let amount = goal.amountDue { Text("\(amount) due by then").font(.footnote).foregroundStyle(.secondary) }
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
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 2) {
        Text("Pledge").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
        Text("$\(goal.pledge)").font(.body.weight(.semibold))
      }
    }.padding(14).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
      .accessibilityElement(children: .combine).task(id: goal.lastTouch) {
        commitment = await GoalCommitment.load(for: goal)
      }
  }

  private var graph: some View {
    AsyncImage(url: URL(string: goal.graphUrl.withCacheBuster(goal.lastTouch))) { image in
      image.resizable().scaledToFit()
    } placeholder: {
      Rectangle().fill(Color(.tertiarySystemFill)).aspectRatio(696.0 / 453.0, contentMode: .fit).overlay(ProgressView())
    }.clipShape(RoundedRectangle(cornerRadius: 14)).frame(maxWidth: .infinity).padding(8).background(
      Color.white,
      in: RoundedRectangle(cornerRadius: 18),
    ).accessibilityLabel("Graph for \(goal.slug). \(goal.safeSum)")
  }

  private var recent: some View {
    let points = goal.recentData.filter { !$0.isDummy }.sorted { $0.daystamp > $1.daystamp }.prefix(5)
    return VStack(alignment: .leading, spacing: 0) {
      Text("Recent").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase).padding(
        .bottom,
        6,
      )
      ForEach(Array(points), id: \.objectID) { point in
        HStack {
          Text(dayLabel(point.daystamp)).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
          Text(point.comment).lineLimit(1)
          Spacer()
          Text(
            goal.hhmmFormat ? EntryFormat.hhmm(point.value.doubleValue) : EntryFormat.number(point.value.doubleValue)
          ).fontWeight(.semibold)
        }.font(.subheadline).padding(.vertical, 10)
        Divider()
      }
      if points.isEmpty { Text("No data yet").foregroundStyle(.secondary).padding(.vertical, 10) }
    }.padding(14).background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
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
