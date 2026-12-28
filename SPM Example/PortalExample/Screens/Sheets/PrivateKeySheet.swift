//
//  PrivateKeySheet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// The private keys of an ejected wallet. Each one stays hidden until it is asked for.
struct PrivateKeySheet: View {
  let keys: [EjectedKey]
  @State private var revealed: Set<String> = []
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: PortalSpace.m) {
      ScreenTitle(title: "Private keys", subtitle: "Anyone with a key controls that wallet.")
      Card {
        ForEach(keys, id: \.chain) { key in
          if key != keys.first { RowDivider() }
          row(key)
        }
      }
      Text("With \"Show sensitive data\" on, these keys also appear in Logs and in shared files.")
        .font(PortalFont.caption)
        .foregroundColor(PortalColor.muted)
      Button("Done") { dismiss() }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("sheet.key.done")
    }
    .padding(PortalSpace.l)
    .padding(.top, PortalSpace.m)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(PortalColor.page.ignoresSafeArea())
    .presentationDetents([.medium])
    .presentationDragIndicator(.visible)
  }

  private func row(_ key: EjectedKey) -> some View {
    let isRevealed = revealed.contains(key.chain)
    return HStack(spacing: PortalSpace.m) {
      VStack(alignment: .leading, spacing: 2) {
        Text(key.chain).font(PortalFont.rowTitle).foregroundColor(PortalColor.ink)
        Text(isRevealed ? key.privateKey : "Hidden")
          .font(isRevealed ? PortalFont.code : PortalFont.caption)
          .foregroundColor(PortalColor.muted)
          .lineLimit(1)
          .truncationMode(.middle)
      }
      Spacer(minLength: PortalSpace.m)
      if isRevealed {
        Button("Copy") { UIPasteboard.general.string = key.privateKey }
          .accessibilityIdentifier("sheet.key.copy.\(key.chain.lowercased())")
      } else {
        Button("Reveal") { revealed.insert(key.chain) }
          .accessibilityIdentifier("sheet.key.reveal.\(key.chain.lowercased())")
      }
    }
    .buttonStyle(LinkButtonStyle())
    .padding(.horizontal, PortalSpace.l)
    .frame(minHeight: 60)
  }
}
