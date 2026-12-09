// Part of BeeSwift. Copyright Beeminder

import BeeKit
import CoreData
import SwiftUI

/// Which goal is open in the side-by-side layout, so the list can highlight it.
final class GoalSelection: ObservableObject {
  @Published var goalID: NSManagedObjectID?
  @Published var showsSelection = false
}

/// The redesigned goal list: Beemergency / Due soon / Later, each row with its deadline and an add button that
/// follows the goal's entry style.
struct GoalListView: View {
  @FetchRequest(sortDescriptors: [SortDescriptor(\Goal.slug)]) private var goals: FetchedResults<Goal>
  @ObservedObject var selection: GoalSelection
  var openGoal: (Goal) -> Void
  var openSettings: () -> Void

  @State private var search = ""
  @State private var entryGoal: Goal?
  @State private var undo: UndoItem?
  @State private var now = Date()
  @State private var refreshError: String?
  @State private var fetchedOnce = false
  /// Bumped when goal types are re-fetched, so rows recompute their defaults.
  @State private var metaVersion = 0
  @AppStorage(Constants.selectedGoalSortKey) private var sort = Constants.urgencyGoalSortString
  @Environment(\.dynamicTypeSize) private var typeSize

  struct UndoItem: Equatable {
    let goal: Goal
    let datapointID: String?
    let text: String
  }

  private var visible: [Goal] {
    let q = search.trimmingCharacters(in: .whitespaces).lowercased()
    let all = Array(goals)
    let filtered =
      q.isEmpty ? all : all.filter { $0.slug.lowercased().contains(q) || $0.title.lowercased().contains(q) }
    switch sort {
    case Constants.nameGoalSortString: return filtered.sorted { $0.slug.lowercased() < $1.slug.lowercased() }
    case Constants.pledgeGoalSortString: return filtered.sorted { ($0.pledge, $1.dueDate) > ($1.pledge, $0.dueDate) }
    case Constants.recentDataGoalSortString: return filtered.sorted { $0.lastTouch > $1.lastTouch }
    default: return filtered.sorted { $0.dueDate < $1.dueDate }
    }
  }

  private var byUrgency: Bool {
    sort != Constants.nameGoalSortString && sort != Constants.pledgeGoalSortString
      && sort != Constants.recentDataGoalSortString
  }

  private var sections: [(title: String, icon: String?, tint: Color, goals: [Goal])] {
    let soon = now.addingTimeInterval(48 * 3600)
    let active = visible.filter { !$0.won }
    let finished = visible.filter { $0.won }
    guard byUrgency else {
      return [
        ("Goals · by \(sort.lowercased())", nil, .secondary, active),
        ("Finished", "flag.checkered", .secondary, finished),
      ].filter { !$0.3.isEmpty }
    }
    let emergency = active.filter { $0.safeBuf <= 0 }
    let dueSoon = active.filter { $0.safeBuf > 0 && $0.dueDate <= soon }
    let later = active.filter { $0.safeBuf > 0 && $0.dueDate > soon }
    return [
      ("Beemergency", "exclamationmark.triangle.fill", .red, emergency), ("Due soon", "clock.fill", .orange, dueSoon),
      ("Later", nil, .secondary, later), ("Finished", "flag.checkered", .secondary, finished),
    ].filter { !$0.goals.isEmpty }
  }

  var body: some View {
    if goals.isEmpty {
      VStack(spacing: 12) {
        if fetchedOnce {
          Text("No goals yet").font(.headline)
          Button("Try again") { Task { await refreshAll() } }
        } else {
          InfinibeeView().frame(width: 260, height: 180)
          Text("Fetching your goals…").foregroundStyle(.secondary)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity).navigationTitle("Goals").task { await refreshAll() }
    } else {
      list
    }
  }

  private var list: some View {
    List {
      if goals.first?.owner.deadbeat == true {
        Section {
          Label(
            "There's a problem with your payment details. Update them on beeminder.com.",
            systemImage: "creditcard.trianglebadge.exclamationmark",
          ).font(.subheadline).foregroundStyle(.red)
        }
      }
      Section {
        Text(subtitle).font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear).listRowInsets(
          EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)
        )
      }
      ForEach(sections, id: \.title) { section in
        Section {
          ForEach(section.goals, id: \.objectID) { goal in
            GoalRow(
              goal: goal,
              now: now,
              selected: selection.showsSelection && selection.goalID == goal.objectID,
              onAdd: { add(to: goal) },
            ).contentShape(Rectangle()).onTapGesture { openGoal(goal) }.accessibilityAction(named: "Open") {
              openGoal(goal)
            }
          }
        } header: {
          Label {
            Text(section.title)
          } icon: {
            if let icon = section.icon { Image(systemName: icon) }
          }.font(.footnote.weight(.semibold)).foregroundStyle(section.tint)
        }
      }
    }.listStyle(.insetGrouped).listSectionSpacing(.compact).navigationTitle("Goals").navigationBarTitleDisplayMode(
      .large
    ).searchable(text: $search, prompt: "Search goals").refreshable { await refreshAll() }.toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        Menu {
          Picker("Sort by", selection: $sort) { ForEach(Constants.goalSortOptions, id: \.self) { Text($0).tag($0) } }
        } label: {
          Image(systemName: "arrow.up.arrow.down")
        }.accessibilityLabel("Sort goals")
        Button(action: openSettings) { Image(systemName: "gearshape") }.accessibilityLabel("Settings")
      }
    }.sheet(item: $entryGoal) { goal in
      NavigationStack {
        ScrollView { EntryForm(goal: goal) { entryGoal = nil }.padding() }.navigationTitle("Add to \(goal.slug)")
          .navigationBarTitleDisplayMode(.inline).toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { entryGoal = nil } }
          }
      }.presentationDetents([.medium, .large])
    }.overlay(alignment: .bottom) { if let undo { undoToast(undo) } }.animation(.snappy, value: undo).alert(
      "Couldn't fetch goals",
      isPresented: Binding(get: { refreshError != nil }, set: { if !$0 { refreshError = nil } }),
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(refreshError ?? "")
    }.task {
      // Keep the countdowns current.
      while !Task.isCancelled {
        now = Date()
        try? await Task.sleep(for: .seconds(30))
      }
    }
  }

  private var subtitle: String {
    let updated = goals.map(\.lastUpdatedLocal).max()
    let count = goals.filter { !$0.won && $0.safeBuf <= 0 }.count
    var parts: [String] = []
    if let updated { parts.append("Updated \(updated.formatted(date: .omitted, time: .shortened))") }
    if count > 0 { parts.append("\(count) beemergenc\(count == 1 ? "y" : "ies")") }
    return parts.joined(separator: " · ")
  }

  private func add(to goal: Goal) {
    switch EntrySettings.style(for: goal) {
    case .oneTap:
      let amount = EntrySettings.amount(for: goal)
      UIImpactFeedbackGenerator(style: .medium).impactOccurred()
      Task {
        do {
          let id = try await DatapointActions.add(
            goal: goal,
            value: amount,
            day: DatapointActions.daystamp(for: goal, daysAgo: 0),
            comment: "",
          )
          showUndo(UndoItem(goal: goal, datapointID: id, text: "Added \(EntryFormat.number(amount)) to \(goal.slug)"))
        } catch { showUndo(UndoItem(goal: goal, datapointID: nil, text: "Couldn't add to \(goal.slug)")) }
      }
    case .automatic: break
    default: entryGoal = goal
    }
  }

  private func showUndo(_ item: UndoItem) {
    undo = item
    Task {
      try? await Task.sleep(for: .seconds(6))
      if undo == item { undo = nil }
    }
  }

  private func undoToast(_ item: UndoItem) -> some View {
    HStack {
      Text(item.text).font(.subheadline.weight(.medium))
      Spacer()
      if let id = item.datapointID {
        Button("Undo") {
          undo = nil
          Task { try? await DatapointActions.delete(goal: item.goal, datapointID: id) }
        }.font(.subheadline.weight(.bold))
      }
    }.padding(.horizontal, 18).frame(minHeight: 52).background(.thickMaterial, in: RoundedRectangle(cornerRadius: 16))
      .padding(.horizontal, 16).padding(.bottom, 12).transition(.move(edge: .bottom).combined(with: .opacity))
  }

  private func refreshAll() async {
    do { try await ServiceLocator.goalManager.refreshGoals() } catch { refreshError = error.localizedDescription }
    await GoalCommitment.loadAll()
    metaVersion += 1
    fetchedOnce = true
    now = Date()
  }
}

/// One goal in the list.
struct GoalRow: View {
  @ObservedObject var goal: Goal
  var now: Date
  var selected: Bool
  var onAdd: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize

  private var due: Date { GoalDeadline.dueDate(now: now, deadline: goal.deadline, safeBuf: goal.safeBuf) }
  private var label: String { GoalDeadline.shortLabel(due: due, now: now) }
  private var countdown: String? { GoalDeadline.countdown(due: due, now: now) }
  /// Re-renders when the goal's entry style changes anywhere (the goal page's menu).
  @AppStorage private var storedStyle: String
  private var style: EntryStyle { EntrySettings.resolve(storedStyle.isEmpty ? nil : storedStyle, for: goal) }

  init(goal: Goal, now: Date, selected: Bool, onAdd: @escaping () -> Void) {
    self.goal = goal
    self.now = now
    self.selected = selected
    self.onAdd = onAdd
    _storedStyle = AppStorage(wrappedValue: "", EntrySettings.styleKey(for: goal))
  }

  var body: some View {
    // The name runs across the top of the row, with the deadline on the right; the details sit underneath.
    VStack(alignment: .leading, spacing: 6) {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(goal.slug).font(.headline).lineLimit(1)
          Spacer(minLength: 8)
          DueBadge(goal: goal, label: label).fixedSize()
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(goal.slug).font(.headline)
          DueBadge(goal: goal, label: label)
        }
      }.accessibilityHidden(true)
      HStack(spacing: 10) {
        if !typeSize.isAccessibilitySize {
          GoalThumbnail(goal: goal).frame(width: 56, height: 38).accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
          Text("$\(goal.pledge)").font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
        addButton
      }
    }.accessibilityElement(children: .contain).overlay(alignment: .topLeading) {
      // One spoken summary for the row; the add button stays its own element.
      Color.clear.accessibilityElement().accessibilityLabel(
        "\(goal.slug), \(GoalDeadline.longLabel(due: due, now: now)), \(subtitle), $\(goal.pledge)"
      ).accessibilityAddTraits(.isButton).accessibilitySortPriority(1)
    }.padding(.vertical, 4).listRowBackground(
      RoundedRectangle(cornerRadius: 0).fill(Color(.secondarySystemGroupedBackground)).overlay(alignment: .leading) {
        if goal.safeBuf <= 0 { Rectangle().fill(.red).frame(width: 4) }
      }.overlay { if selected { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2.5) } }
    )
  }

  private var subtitle: String {
    if style == .automatic, let source = goal.humanizedAutodata { return "Automatic · \(source)" }
    if let countdown {
      let amount = goal.dueText(short: true).map { "\($0) · " } ?? ""
      return amount + countdown
    }
    return goal.title.isEmpty ? goal.limSum : goal.title
  }

  @ViewBuilder private var addButton: some View {
    if goal.won {
      Image(systemName: "flag.checkered").foregroundStyle(.secondary).frame(width: 44, height: 44).accessibilityLabel(
        "Finished"
      )
    } else {
      styleButton
    }
  }

  @ViewBuilder private var styleButton: some View {
    switch style {
    case .automatic:
      Image(systemName: "arrow.triangle.2.circlepath").font(.footnote).foregroundStyle(.secondary).frame(
        width: 44,
        height: 44,
      ).accessibilityLabel("Automatic")
    case .oneTap:
      Button(action: onAdd) {
        Text("+\(EntryFormat.number(EntrySettings.amount(for: goal)))").font(.subheadline.weight(.bold)).frame(
          width: 44,
          height: 44,
        )
      }.buttonStyle(.borderless).background(Color.accentColor.opacity(0.14), in: Circle()).accessibilityLabel(
        "Add \(EntryFormat.number(EntrySettings.amount(for: goal))) to \(goal.slug)"
      )
    default:
      Button(action: onAdd) { Image(systemName: "square.and.pencil").frame(width: 44, height: 44) }.buttonStyle(
        .borderless
      ).background(Color.accentColor.opacity(0.14), in: Circle()).accessibilityLabel("Add data to \(goal.slug)")
    }
  }
}

struct DueBadge: View {
  @ObservedObject var goal: Goal
  var label: String

  var body: some View {
    Label(label, systemImage: icon).font(.subheadline.weight(.semibold)).foregroundStyle(color).labelStyle(
      .titleAndIcon
    ).lineLimit(1)
  }

  private var icon: String {
    switch goal.safeBuf {
    case ..<1: "exclamationmark.triangle.fill"
    case 1: "clock.fill"
    default: "checkmark.circle.fill"
    }
  }

  private var color: Color {
    switch goal.safeBuf {
    case ..<1: Color(red: 0.78, green: 0.16, blue: 0.18)
    case 1: Color(red: 0.70, green: 0.33, blue: 0.0)
    case 2: Color(red: 0.12, green: 0.37, blue: 0.84)
    default: Color(red: 0.11, green: 0.48, blue: 0.30)
    }
  }
}

/// Beeminder's own thumbnail of the goal's graph.
struct GoalThumbnail: View {
  @ObservedObject var goal: Goal
  var body: some View {
    Group {
      if goal.queued {
        // Beeminder is redrawing this goal's graph.
        Color.white.overlay(InfinibeeView())
      } else {
        AsyncImage(url: URL(string: goal.thumbUrl.withCacheBuster(goal.lastTouch))) { image in
          image.resizable().scaledToFill()
        } placeholder: {
          Color.white.overlay(InfinibeeView())
        }
      }
    }.clipShape(RoundedRectangle(cornerRadius: 8))
  }
}

extension String {
  func withCacheBuster(_ stamp: String) -> String {
    let join = contains("?") ? "&" : "?"
    return self + join + "proctime=" + (stamp.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
  }
}

extension Goal: @retroactive Identifiable {}
