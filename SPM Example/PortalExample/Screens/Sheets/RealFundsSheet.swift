//
//  RealFundsSheet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// Asks before a use case spends real money. A switch in Settings turns it off.
struct RealFundsSheet: View {
  let spending: RealSpending
  let onSend: () -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: PortalSpace.m) {
        ScreenTitle(title: spending.title, subtitle: spending.message)
        Card {
          KeyValueRow(label: "Action", value: spending.action)
          ForEach(spending.details, id: \.label) { detail in
            RowDivider()
            KeyValueRow(label: detail.label, value: detail.value)
          }
          if let balance = spending.balance {
            RowDivider()
            KeyValueRow(label: "Wallet balance", value: balance)
          }
        }
        Text("You can turn this step off in Settings.")
          .font(PortalFont.caption)
          .foregroundColor(PortalColor.faint)
      }
      .padding(PortalSpace.l)
      .padding(.top, PortalSpace.m)
    }
    // Always in sight, however long the details are.
    .safeAreaInset(edge: .bottom) { buttons }
    .background(PortalColor.page.ignoresSafeArea())
    .presentationDetents([.fraction(0.8), .large])
    .presentationDragIndicator(.visible)
  }

  private var buttons: some View {
    VStack(spacing: PortalSpace.m) {
      Button(spending.button) {
        dismiss()
        onSend()
      }
      .buttonStyle(PrimaryButtonStyle())
      .accessibilityIdentifier("sheet.confirm.send")
      Button("Cancel") { dismiss() }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("sheet.confirm.cancel")
    }
    .padding(PortalSpace.l)
    .background(PortalColor.page)
  }
}
