//
//  Inputs.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// The look shared by everything a person types into.
private struct FieldBox: ViewModifier {
  func body(content: Content) -> some View {
    content
      .font(PortalFont.body)
      .foregroundColor(PortalColor.ink)
      .padding(.horizontal, PortalSpace.m)
      .frame(minHeight: PortalSize.touchTarget)
      .background(PortalColor.field)
      .clipShape(RoundedRectangle(cornerRadius: PortalRadius.control))
      .overlay(RoundedRectangle(cornerRadius: PortalRadius.control).stroke(PortalColor.line))
  }
}

/// A text field with its label above.
struct LabeledField: View {
  let label: String
  @Binding var text: String
  var isSecret = false
  /// The ID of the field itself.
  var id = ""

  var body: some View {
    VStack(alignment: .leading, spacing: PortalSpace.s) {
      Text(label).font(PortalFont.captionStrong).foregroundColor(PortalColor.muted)
      Group {
        if isSecret {
          SecureField(label, text: $text)
        } else {
          TextField(label, text: $text)
        }
      }
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      .accessibilityIdentifier(id)
      .modifier(FieldBox())
    }
  }
}

/// A search box.
struct SearchField: View {
  let prompt: String
  @Binding var text: String

  var body: some View {
    HStack(spacing: PortalSpace.s) {
      Image(systemName: "magnifyingglass").foregroundColor(PortalColor.icon).accessibilityHidden(true)
      TextField("", text: $text, prompt: Text(prompt).foregroundColor(PortalColor.faint))
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
    }
    .modifier(FieldBox())
  }
}

/// A card row whose value can be edited in place.
///
/// A tap anywhere in the row starts typing, with the old value selected, so new text replaces it.
struct TextInputRow: View {
  let label: String
  @Binding var text: String
  /// Shown while it is empty. `nil` for the label.
  var placeholder: String?
  var isSecret = false
  var isCode = false
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(spacing: PortalSpace.m) {
      // The field has the same label, so this one would only be read twice.
      Text(label).font(PortalFont.row).foregroundColor(PortalColor.muted).accessibilityHidden(true)
      Group {
        if isSecret {
          SecureField(placeholder ?? label, text: $text)
        } else {
          TextField(placeholder ?? label, text: $text)
        }
      }
      .accessibilityLabel(label)
      .font(isCode ? PortalFont.code : PortalFont.row)
      .foregroundColor(PortalColor.ink)
      .multilineTextAlignment(.trailing)
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      .focused($isFocused)
    }
    .padding(.horizontal, PortalSpace.l)
    .frame(minHeight: PortalSize.touchTarget)
    .contentShape(Rectangle())
    .onTapGesture { isFocused = true }
    .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
      // One turn later, because the tap itself places the cursor after this notification.
      DispatchQueue.main.async {
        guard isFocused, let field = note.object as? UITextField else { return }
        field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument)
      }
    }
  }
}

/// A card row for JSON, which needs the whole width and more than one line.
struct JSONInputRow: View {
  let label: String
  @Binding var text: String

  var body: some View {
    VStack(alignment: .leading, spacing: PortalSpace.s) {
      Text(label).font(PortalFont.row).foregroundColor(PortalColor.muted).accessibilityHidden(true)
      TextField(label, text: $text, axis: .vertical)
        .lineLimit(1 ... 8)
        .font(PortalFont.code)
        .foregroundColor(PortalColor.ink)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
    }
    .padding(.horizontal, PortalSpace.l)
    .padding(.vertical, PortalSpace.m)
  }
}

/// A card row whose value is picked from a list. A tap anywhere in the row opens it.
struct ChoiceInputRow: View {
  struct Option: Hashable {
    let value: String
    let title: String
  }

  let label: String
  let options: [Option]
  @Binding var selection: String
  /// Shown while nothing is selected.
  var placeholder = ""

  private var selectedTitle: String {
    options.first { $0.value == selection }?.title ?? (selection.isEmpty ? placeholder : selection)
  }

  var body: some View {
    Menu {
      Picker(label, selection: $selection) {
        ForEach(options, id: \.self) { Text($0.title).tag($0.value) }
      }
    } label: {
      HStack(spacing: PortalSpace.xs) {
        Text(label).font(PortalFont.row).foregroundColor(PortalColor.muted)
        Spacer(minLength: PortalSpace.m)
        Text(selectedTitle).font(PortalFont.row).foregroundColor(PortalColor.ink)
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundColor(PortalColor.icon)
      }
      .padding(.horizontal, PortalSpace.l)
      .frame(minHeight: PortalSize.touchTarget)
      .contentShape(Rectangle())
    }
    .accessibilityLabel(label)
    .accessibilityValue(selectedTitle)
  }
}

/// A choice between a few options that are all visible.
struct SegmentedControl<Value: Hashable>: View {
  let options: [(value: Value, title: String, id: String)]
  @Binding var selection: Value

  var body: some View {
    HStack(spacing: 0) {
      ForEach(options, id: \.value) { option in
        let isSelected = option.value == selection
        Button { selection = option.value } label: {
          Text(option.title)
            .font(isSelected ? PortalFont.rowStrong : PortalFont.row)
            .foregroundColor(isSelected ? PortalColor.ink : PortalColor.muted)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(isSelected ? PortalColor.thumb : .clear)
            .clipShape(RoundedRectangle(cornerRadius: PortalRadius.thumb))
            .frame(minHeight: PortalSize.touchTarget - 4)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(option.id)
      }
    }
    .padding(.horizontal, 2)
    .background(PortalColor.track)
    .clipShape(RoundedRectangle(cornerRadius: PortalRadius.track))
  }
}

#Preview {
  ThemePreview {
    LabeledField(label: "Username", text: .constant("sanity-ios-1226"))
    LabeledField(label: "Password", text: .constant("secret"), isSecret: true)
    SearchField(prompt: "Search features", text: .constant(""))
    SegmentedControl(options: [(1, "Production", "a"), (2, "Staging", "b"), (3, "Local", "c")], selection: .constant(2))
    Card {
      ChoiceInputRow(label: "Network", options: [.init(value: "a", title: "Monad testnet")], selection: .constant("a"))
      RowDivider()
      TextInputRow(label: "Message", text: .constant("Hello from Portal"))
      RowDivider()
      TextInputRow(label: "Password", text: .constant("secret"), isSecret: true)
    }
  }
}
