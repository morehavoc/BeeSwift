// Part of BeeSwift. Copyright Beeminder

import BeeKit
import SwiftUI

/// The datapoint form: a big value, quick amounts, Today / Yesterday / Other, a comment and Add.
/// Shown as a sheet on phones and inline beside the graph on a wide screen.
struct EntryForm: View {
  @ObservedObject var goal: Goal
  var inline = false
  var onDone: (() -> Void)?

  @State private var valueText = ""
  @State private var comment = ""
  @State private var daysAgo = 0
  @State private var otherDate = Date()
  @State private var pickingDate = false
  @State private var sending = false
  @State private var error: String?
  @FocusState private var valueFocused: Bool
  /// The value starts selected, so typing replaces it.
  @State private var valueSelection: TextSelection?

  private var style: EntryStyle { EntrySettings.style(for: goal) }
  private var isTime: Bool { style == .time || goal.hhmmFormat }

  private var parsedValue: Double? {
    let text = valueText.trimmingCharacters(in: .whitespaces)
    return isTime ? EntryFormat.parseTime(text) : Double(text.replacingOccurrences(of: ",", with: "."))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      valueRow
      if let hint { Text(hint).font(.footnote).foregroundStyle(.secondary) }
      quickRow
      dateRow
      TextField("Comment (optional)", text: $comment).padding(12).background(
        Color(.secondarySystemFill),
        in: RoundedRectangle(cornerRadius: 12),
      )
      if let error { Text(error).font(.footnote).foregroundStyle(.red) }
      Button(action: submit) {
        Group {
          if sending {
            InfinibeeView().frame(width: 140, height: 44).accessibilityLabel("Adding")
          } else {
            Text(addTitle).font(.headline)
          }
        }.frame(maxWidth: .infinity, minHeight: 50)
      }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14)).disabled(
        parsedValue == nil || sending
      )
    }.onAppear {
      if valueText.isEmpty { valueText = initialValue }
      if !inline {
        valueFocused = true
        // Select the starting value once the field has focus, so typing replaces it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
          valueSelection = TextSelection(range: valueText.startIndex..<valueText.endIndex)
        }
      }
    }.sheet(isPresented: $pickingDate) { datePicker }
  }

  private var placeholder: String {
    if isTime { return "0:00" }
    if style == .typeNumber, let last = goal.suggestedNextValue { return EntryFormat.number(last.doubleValue) }
    return "0"
  }

  private var addTitle: String {
    guard let v = parsedValue else { return "Add" }
    return "Add " + (isTime ? EntryFormat.hhmm(v) : EntryFormat.number(v))
  }

  private var initialValue: String {
    if isTime { return "" }
    if style == .oneTap { return EntryFormat.number(EntrySettings.amount(for: goal)) }
    // Typed goals start empty: the last value shows as the placeholder and in the hint.
    if style == .typeNumber { return "" }
    return "1"
  }

  private var hint: String? {
    if isTime, let v = parsedValue { return "Saved as \(EntryFormat.number((v * 100).rounded() / 100)) h" }
    if style == .typeNumber, let last = goal.suggestedNextValue {
      return "Last: \(EntryFormat.number(last.doubleValue))"
    }
    return nil
  }

  private var valueRow: some View {
    HStack(spacing: 12) {
      if !isTime { stepButton("minus", "Decrease") { adjust(-1) } }
      TextField(placeholder, text: $valueText, selection: $valueSelection).font(
        .system(size: 38, weight: .semibold, design: .rounded)
      ).keyboardType(isTime ? .numbersAndPunctuation : .decimalPad).focused($valueFocused).multilineTextAlignment(
        .center
      ).padding(.vertical, 6).frame(maxWidth: .infinity).background(
        Color(.secondarySystemFill),
        in: RoundedRectangle(cornerRadius: 14),
      ).accessibilityLabel(isTime ? "Time, hours and minutes" : "Value")
      if !isTime { stepButton("plus", "Increase") { adjust(1) } }
    }
  }

  private func stepButton(_ image: String, _ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Image(systemName: image).font(.title3.weight(.semibold)).frame(width: 48, height: 48) }
      .buttonStyle(.bordered).buttonBorderShape(.circle).accessibilityLabel(label)
  }

  @ViewBuilder private var quickRow: some View {
    if style == .quickAmounts || isTime {
      let amounts = EntrySettings.quickAmounts(for: goal)
      HStack(spacing: 8) {
        ForEach(amounts, id: \.self) { amount in
          Button {
            valueText = isTime ? EntryFormat.hhmm(amount) : EntryFormat.number(amount)
          } label: {
            Text(isTime ? EntryFormat.hhmm(amount) : EntryFormat.number(amount)).frame(
              maxWidth: .infinity,
              minHeight: 44,
            )
          }.buttonStyle(.bordered).accessibilityLabel(
            "Set \(isTime ? EntryFormat.hhmm(amount) : EntryFormat.number(amount))"
          )
        }
      }
    }
  }

  private var dateRow: some View {
    ViewThatFits {
      HStack(spacing: 8) { dateChips }
      VStack(spacing: 8) { dateChips }
    }
  }

  @ViewBuilder private var dateChips: some View {
    dateChip("Today", selected: daysAgo == 0) { daysAgo = 0 }
    dateChip("Yesterday", selected: daysAgo == 1) { daysAgo = 1 }
    dateChip(daysAgo > 1 ? otherDate.formatted(.dateTime.month(.abbreviated).day()) : "Other…", selected: daysAgo > 1) {
      pickingDate = true
    }
  }

  private func dateChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
    }.buttonStyle(.plain).foregroundStyle(selected ? Color(.systemBackground) : Color.primary).background(
      selected ? Color.primary : Color(.secondarySystemFill),
      in: RoundedRectangle(cornerRadius: 12),
    ).accessibilityAddTraits(selected ? .isSelected : [])
  }

  private var datePicker: some View {
    NavigationStack {
      DatePicker("Day", selection: $otherDate, in: ...Date(), displayedComponents: .date).datePickerStyle(.graphical)
        .padding().navigationTitle("Pick a day").navigationBarTitleDisplayMode(.inline).toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") {
              let today = Calendar.current.startOfDay(for: Date())
              let picked = Calendar.current.startOfDay(for: otherDate)
              daysAgo = max(0, Calendar.current.dateComponents([.day], from: picked, to: today).day ?? 0)
              pickingDate = false
            }
          }
        }
    }.presentationDetents([.medium, .large])
  }

  private func adjust(_ delta: Double) {
    let current = parsedValue ?? 0
    valueText = EntryFormat.number(max(current + delta, 0))
  }

  private func submit() {
    guard let value = parsedValue else { return }
    sending = true
    error = nil
    Task {
      do {
        try await DatapointActions.add(
          goal: goal,
          value: value,
          day: DatapointActions.daystamp(for: goal, daysAgo: daysAgo),
          comment: comment,
        )
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        comment = ""
        daysAgo = 0
        valueText = initialValue
        onDone?()
      } catch { self.error = "Couldn't add it: \(error.localizedDescription)" }
      sending = false
    }
  }
}
