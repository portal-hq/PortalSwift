//
//  Card.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// A bordered box that groups rows.
struct Card<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 0) { content }
      .modifier(CardBox())
  }
}

/// The box itself, for content that brings its own layout.
struct CardBox: ViewModifier {
  func body(content: Content) -> some View {
    content
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(PortalColor.card)
      .clipShape(RoundedRectangle(cornerRadius: PortalRadius.card))
      .overlay(RoundedRectangle(cornerRadius: PortalRadius.card).stroke(PortalColor.line))
  }
}

/// The line between two rows of a card.
struct RowDivider: View {
  var body: some View {
    PortalColor.hairline.frame(height: 1)
  }
}

/// The heading above a card.
struct SectionTitle: View {
  let text: String

  var body: some View {
    Text(text)
      .font(PortalFont.rowStrong)
      .foregroundColor(PortalColor.ink2)
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityAddTraits(.isHeader)
  }
}

/// The heading inside a card.
struct CardTitle: View {
  let text: String

  var body: some View {
    Text(text)
      .font(PortalFont.header)
      .foregroundColor(PortalColor.ink)
      .padding(PortalSpace.l)
      .accessibilityAddTraits(.isHeader)
  }
}

/// A message that needs attention: what happened, and what to do about it.
struct Notice: View {
  let tone: Tone
  let title: String
  let message: String

  var body: some View {
    VStack(alignment: .leading, spacing: PortalSpace.xs) {
      Text(title).font(PortalFont.rowStrong).foregroundColor(tone == .danger ? tone.color : Tone.attention.color)
      Text(message).font(PortalFont.caption).foregroundColor(PortalColor.ink2)
    }
    .padding(PortalSpace.m)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(tone == .danger ? PortalColor.dangerBg : PortalColor.amberBg)
    .clipShape(RoundedRectangle(cornerRadius: PortalRadius.control))
  }
}

#Preview {
  ThemePreview {
    SectionTitle(text: "Wallet state")
    Card {
      CardTitle(text: "Result")
      RowDivider()
      KeyValueRow(label: "Network", value: "Monad testnet")
    }
    Notice(tone: .danger, title: "Insufficient funds for gas", message: "Fund the wallet from the faucet, then run again.")
    Notice(tone: .attention, title: "Waiting for you", message: "Approve the passkey prompt on this device.")
  }
}
