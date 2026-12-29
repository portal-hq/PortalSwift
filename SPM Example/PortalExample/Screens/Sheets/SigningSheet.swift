//
//  SigningSheet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// Asks before a signature, while "Ask before signing" is on in Settings.
struct SigningSheet: View {
  let request: SigningRequest
  let networkName: String
  let onApprove: () -> Void
  let onReject: () -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: PortalSpace.m) {
        ScreenTitle(title: "Sign this request?", subtitle: "Nothing is signed until you approve.")
        Card {
          KeyValueRow(label: "Method", value: request.method, isCode: true)
          RowDivider()
          KeyValueRow(label: "Network", value: networkName)
        }
        SectionTitle(text: "Message")
        Card {
          Text(request.content)
            .font(PortalFont.code)
            .foregroundColor(PortalColor.ink)
            .textSelection(.enabled)
            .padding(PortalSpace.l)
            .accessibilityIdentifier("sheet.sign.message")
        }
      }
      .padding(PortalSpace.l)
      .padding(.top, PortalSpace.m)
    }
    // Always in sight, however long the message is.
    .safeAreaInset(edge: .bottom) { buttons }
    .background(PortalColor.page.ignoresSafeArea())
    .presentationDetents([.fraction(0.7), .large])
    // The SDK waits for an answer, so the sheet can't just be swiped away.
    .interactiveDismissDisabled()
  }

  private var buttons: some View {
    VStack(spacing: PortalSpace.m) {
      Button("Approve", action: onApprove)
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("sheet.sign.approve")
      Button("Reject", action: onReject)
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("sheet.sign.reject")
    }
    .padding(PortalSpace.l)
    .background(PortalColor.page)
  }
}
