// Part of BeeSwift. Copyright Beeminder

import BeeKit
import SwiftUI

/// Edit or delete an existing datapoint. The value is free text, so "1:30", "82.4" or "3" all work, and the
/// day and comment can change too. Sent to Beeminder as urtext, like the old edit screen.
struct EditDatapointSheet: View {
  @ObservedObject var goal: Goal
  let datapoint: DataPoint
  var onDone: () -> Void

  @State private var valueText = ""
  @State private var comment = ""
  @State private var day = Date()
  @State private var busy = false
  @State private var error: String?
  @State private var confirmingDelete = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Value", text: $valueText).font(.system(size: 30, weight: .semibold, design: .rounded))
            .keyboardType(.numbersAndPunctuation).autocorrectionDisabled().accessibilityLabel("Value")
        } header: {
          Text("Value")
        } footer: {
          Text(goal.hhmmFormat ? "Type a number or a time like 1:30." : "Type any number; decimals and 1:30 work.")
        }
        Section("Day") { DatePicker("Day", selection: $day, in: ...Date(), displayedComponents: .date) }
        Section("Comment") { TextField("Comment", text: $comment, axis: .vertical).lineLimit(1...5) }
        if let error { Section { Text(error).foregroundStyle(.red) } }
        Section { Button("Delete datapoint", role: .destructive) { confirmingDelete = true }.disabled(busy) }
      }.navigationTitle("Edit datapoint").navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onDone) }
        ToolbarItem(placement: .confirmationAction) {
          if busy {
            InfinibeeView().frame(width: 72, height: 32)
          } else {
            Button("Save", action: save).disabled(parsed == nil)
          }
        }
      }.alert("Delete this datapoint?", isPresented: $confirmingDelete) {
        Button("Delete", role: .destructive, action: delete)
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("It's removed from \(goal.slug) on Beeminder.")
      }
    }.onAppear(perform: load)
  }

  private var parsed: Double? {
    EntryFormat.parseTime(valueText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
  }

  private func load() {
    let v = datapoint.value.doubleValue
    valueText = goal.hhmmFormat ? EntryFormat.hhmm(v) : EntryFormat.number(v)
    comment = datapoint.comment
    let d = datapoint.daystamp
    day = Calendar.current.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: 12)) ?? Date()
  }

  private func save() {
    guard let value = parsed else { return }
    busy = true
    error = nil
    let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
    let date = String(format: "%04d %02d %02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    let urtext = "\(date) \(EntryFormat.number(value)) \"\(comment.replacingOccurrences(of: "\"", with: "'"))\""
    Task {
      do {
        _ = try await ServiceLocator.requestManager.put(
          url: "api/v1/users/{username}/goals/\(goal.slug)/datapoints/\(datapoint.id).json",
          parameters: ["urtext": urtext],
        )
        await DatapointActions.refresh(goal)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onDone()
      } catch { self.error = "Couldn't save: \(error.localizedDescription)" }
      busy = false
    }
  }

  private func delete() {
    busy = true
    Task {
      do {
        try await DatapointActions.delete(goal: goal, datapointID: datapoint.id)
        onDone()
      } catch { self.error = "Couldn't delete: \(error.localizedDescription)" }
      busy = false
    }
  }
}
