//
//  SignOutSheet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// Asks before a suite replaces the signed-in user.
struct SignOutSheet: View {
  let onContinue: () -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: PortalSpace.m) {
      ScreenTitle(
        title: "Sign out first?",
        subtitle: "The suite signs up its own users, so you are signed out. Your wallet stays on this device."
      )
      Button("Sign out and start") {
        dismiss()
        onContinue()
      }
      .buttonStyle(PrimaryButtonStyle())
      .accessibilityIdentifier("sheet.signOut.continue")
      Button("Cancel") { dismiss() }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("sheet.signOut.cancel")
    }
    .padding(PortalSpace.l)
    .padding(.top, PortalSpace.m)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(PortalColor.page.ignoresSafeArea())
    .presentationDetents([.height(260)])
    .presentationDragIndicator(.visible)
  }
}
