//
//  PasswordSheet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// Asks for the password of a backup.
struct PasswordSheet: View {
  let onContinue: (String) -> Void
  @State private var password = ""
  @FocusState private var isFocused: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: PortalSpace.m) {
      ScreenTitle(title: "Backup password", subtitle: "This password encrypts the backup. You need it again to recover the wallet.")
      LabeledField(label: "Password", text: $password, isSecret: true, id: "sheet.password.input")
        .focused($isFocused)
      Button("Continue") {
        dismiss()
        onContinue(password)
      }
      .buttonStyle(PrimaryButtonStyle())
      .disabled(password.count < UseCaseViewModel.shortestSecret)
      .accessibilityIdentifier("sheet.password.continue")
      Button("Cancel") { dismiss() }
        .buttonStyle(LinkButtonStyle())
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("sheet.password.cancel")
    }
    .padding(PortalSpace.l)
    .padding(.top, PortalSpace.m)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(PortalColor.page.ignoresSafeArea())
    .presentationDetents([.height(320)])
    .presentationDragIndicator(.visible)
    .onAppear { isFocused = true }
  }
}
