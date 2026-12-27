//
//  Status.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// A dot with a word. A state that needs attention also gets a colored background.
struct StatusBadge: View {
  let tone: Tone
  let text: String

  private var background: Color? {
    switch tone {
    case .danger: return PortalColor.dangerBg
    case .attention: return PortalColor.amberBg
    case .neutral, .running, .success: return nil
    }
  }

  var body: some View {
    HStack(spacing: 6) {
      StatusDot(tone: tone)
      Text(text)
        .font(PortalFont.captionStrong)
        .foregroundColor(background == nil ? PortalColor.ink2 : tone.color)
    }
    .padding(.horizontal, background == nil ? 0 : PortalSpace.s)
    .padding(.vertical, background == nil ? 0 : PortalSpace.xs)
    .background(background)
    .clipShape(RoundedRectangle(cornerRadius: PortalRadius.control))
  }
}

/// A quiet label that says what kind of thing something is.
struct Tag: View {
  let text: String

  var body: some View {
    Text(text)
      .font(PortalFont.caption)
      .foregroundColor(PortalColor.muted)
      .padding(.horizontal, PortalSpace.s)
      .padding(.vertical, 2)
      .overlay(RoundedRectangle(cornerRadius: 6).stroke(PortalColor.line))
  }
}

/// Filled for a known state, hollow for one that isn't reached or isn't met.
struct StatusDot: View {
  let tone: Tone
  var isFilled = true

  var body: some View {
    Circle()
      .strokeBorder(tone.color, lineWidth: 1.5)
      .background(Circle().fill(isFilled ? tone.color : .clear))
      .frame(width: 7, height: 7)
      .accessibilityHidden(true)
  }
}

/// The bar pinned under the header. It says what state the screen is in, however far it scrolls.
struct StatusStrip: View {
  let tone: Tone
  let text: String
  var detail: String?
  /// The ID of the word itself. The strip has its own ID, set by the screen.
  var textID = ""

  var body: some View {
    HStack(spacing: PortalSpace.s) {
      StatusDot(tone: tone, isFilled: tone != .neutral)
      Text(text)
        .font(PortalFont.rowStrong)
        .foregroundColor(tone == .danger ? tone.color : PortalColor.ink)
        .accessibilityIdentifier(textID)
      Spacer()
      if let detail {
        Text(detail).font(PortalFont.caption).foregroundColor(PortalColor.muted)
      }
    }
    .padding(.horizontal, PortalSpace.l)
    .frame(maxWidth: .infinity, minHeight: 32)
    .background(PortalColor.card)
    .overlay(alignment: .top) { RowDivider() }
    .overlay(alignment: .bottom) { RowDivider() }
    .accessibilityElement(children: .contain)
  }
}

/// One step of a flow.
struct StepRow: View {
  enum Progress { case waiting, running, done, failed }

  let title: String
  let state: Progress
  let detail: String

  var body: some View {
    HStack(spacing: PortalSpace.m) {
      icon.frame(width: 16, height: 16)
      Text(title)
        .font(PortalFont.row)
        .foregroundColor(state == .waiting ? PortalColor.muted : PortalColor.ink)
      Spacer()
      Text(detail)
        .font(PortalFont.caption)
        .foregroundColor(state == .failed ? PortalColor.danger : PortalColor.muted)
    }
    .padding(.horizontal, PortalSpace.l)
    .frame(minHeight: PortalSize.touchTarget)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private var icon: some View {
    switch state {
    case .waiting: Image(systemName: "circle").foregroundColor(PortalColor.lineStrong)
    case .running: ProgressView().controlSize(.small)
    case .done: Image(systemName: "checkmark.circle.fill").foregroundColor(PortalColor.success)
    case .failed: Image(systemName: "xmark.circle.fill").foregroundColor(PortalColor.danger)
    }
  }
}

#Preview {
  ThemePreview {
    HStack {
      StatusBadge(tone: .success, text: "Passed")
      StatusBadge(tone: .danger, text: "Failed")
      StatusBadge(tone: .attention, text: "Blocked")
      StatusBadge(tone: .neutral, text: "Not run")
      Tag(text: "Mainnet")
    }
    StatusStrip(tone: .success, text: "Passed", detail: "2 checks · 4.2 s")
    StatusStrip(tone: .running, text: "Running", detail: "Step 2 of 3")
    Card {
      StepRow(title: "Back up the wallet", state: .done, detail: "18.4 s")
      StepRow(title: "Store the cipher text", state: .running, detail: "Running")
      StepRow(title: "Confirm the backup", state: .waiting, detail: "")
    }
  }
}
