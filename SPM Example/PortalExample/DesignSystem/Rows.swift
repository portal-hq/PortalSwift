//
//  Rows.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI
import UIKit

/// A label with its value. A copyable value copies in full, even when it is shown shortened.
struct KeyValueRow: View {
  let label: String
  let value: String
  var isCode = false
  var canCopy = false

  var body: some View {
    HStack(spacing: PortalSpace.m) {
      Text(label).font(PortalFont.row).foregroundColor(PortalColor.muted)
      Spacer(minLength: PortalSpace.m)
      Text(value)
        .font(isCode ? PortalFont.code : PortalFont.row)
        .foregroundColor(isCode ? PortalColor.ink2 : PortalColor.ink)
        .lineLimit(1)
        .truncationMode(.middle)
      if canCopy {
        Button { UIPasteboard.general.string = value } label: {
          Image(systemName: "doc.on.doc").font(.system(size: 12)).foregroundColor(PortalColor.faint)
        }
        .accessibilityLabel("Copy \(label)")
      }
    }
    .padding(.horizontal, PortalSpace.l)
    .frame(minHeight: 40)
  }
}

/// A row that opens something. `detail` is shown on the right, before the arrow.
struct NavigationRow<Detail: View>: View {
  let title: String
  var subtitle: String?
  /// False for a row that is listed but can't be opened.
  var hasArrow = true
  @ViewBuilder let detail: Detail

  var body: some View {
    HStack(spacing: PortalSpace.s) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(subtitle == nil ? PortalFont.row : PortalFont.rowTitle)
          .foregroundColor(hasArrow ? PortalColor.ink : PortalColor.muted)
        if let subtitle {
          Text(subtitle).font(PortalFont.caption).foregroundColor(PortalColor.muted)
        }
      }
      .multilineTextAlignment(.leading)
      Spacer(minLength: PortalSpace.s)
      detail
      if hasArrow {
        Image(systemName: "chevron.right")
          .font(.system(size: 12, weight: .semibold))
          .foregroundColor(PortalColor.icon)
      }
    }
    .padding(.horizontal, PortalSpace.l)
    .padding(.vertical, PortalSpace.s)
    .frame(minHeight: PortalSize.touchTarget)
    .contentShape(Rectangle())
  }
}

/// One of several choices, of which one is selected.
struct SelectRow: View {
  let title: String
  let subtitle: String
  let isSelected: Bool
  let select: () -> Void

  var body: some View {
    Button(action: select) {
      HStack(spacing: PortalSpace.m) {
        Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
          .foregroundColor(isSelected ? PortalColor.accent : PortalColor.icon)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(PortalFont.rowTitle).foregroundColor(PortalColor.ink)
          Text(subtitle).font(PortalFont.caption).foregroundColor(PortalColor.muted)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, PortalSpace.l)
      .padding(.vertical, PortalSpace.s)
      .frame(minHeight: PortalSize.touchTarget)
      .contentShape(Rectangle())
    }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// A labelled switch. A tap anywhere in the row flips it, not only a tap on the switch.
struct ToggleRow: View {
  let title: String
  @Binding var isOn: Bool

  var body: some View {
    Toggle(title, isOn: $isOn)
      .font(PortalFont.row)
      .foregroundColor(PortalColor.ink)
      .tint(PortalColor.accent)
      .allowsHitTesting(false)
      .padding(.horizontal, PortalSpace.l)
      .frame(minHeight: PortalSize.touchTarget)
      .contentShape(Rectangle())
      .onTapGesture { isOn.toggle() }
  }
}

#Preview {
  ThemePreview {
    Card {
      KeyValueRow(label: "Network", value: "Monad testnet")
      RowDivider()
      KeyValueRow(label: "Hash", value: "0x71d4c2a9b0f35e08a771d4c2a9b0f35e08a7", isCode: true, canCopy: true)
      RowDivider()
      NavigationRow(title: "Signing") { Text("6").font(PortalFont.caption) }
      RowDivider()
      NavigationRow(title: "Send asset", subtitle: "sendAsset with an idempotency key") { StatusBadge(tone: .danger, text: "Failed") }
      RowDivider()
      ToggleRow(title: "Account abstraction", isOn: .constant(true))
    }
  }
}
