//
//  SignInScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

struct SignInScreen: View {
  @EnvironmentObject private var settings: AppSettings
  @StateObject private var model: SignInViewModel

  init(model: @autoclosure @escaping () -> SignInViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    AppScreen(showsLogo: true) {} pinned: {} content: {
      ScreenTitle(title: "Sign in", subtitle: "Use a demo user, or your own Portal sign-in.")
        .padding(.bottom, PortalSpace.s)

      SectionTitle(text: "Environment")
      SegmentedControl(
        options: PortalEnvironment.allCases.map { ($0, $0.title, "signin.environment.\($0.rawValue)") },
        selection: settings.binding(\.environment)
      )
      SectionTitle(text: "Backups")
      SegmentedControl(
        options: BackupMode.allCases.map { ($0, $0.title, "signin.backupMode.\($0.rawValue)") },
        selection: settings.binding(\.backupMode)
      )
      Card {
        ToggleRow(title: "Account abstraction", isOn: settings.binding(\.isAccountAbstracted))
          .accessibilityIdentifier("signin.accountAbstraction")
      }

      LabeledField(label: "Username", text: $model.username, id: "signin.username")
        .padding(.top, PortalSpace.s)
      if let error = model.error {
        Notice(tone: .danger, title: "Couldn't sign in", message: error)
          .accessibilityIdentifier("signin.error")
      }
      HStack(spacing: PortalSpace.m) {
        Button("Sign in") { Task { await model.signIn() } }
          .buttonStyle(PrimaryButtonStyle())
          .accessibilityIdentifier("signin.signIn")
        Button("Sign up") { Task { await model.signUp(isAccountAbstracted: settings.options.isAccountAbstracted) } }
          .buttonStyle(SecondaryButtonStyle())
          .accessibilityIdentifier("signin.signUp")
      }
      .disabled(!model.canSubmit)

      Button("Sign in with Portal (not available yet)") {}
        .buttonStyle(SecondaryButtonStyle())
        .disabled(true)
        .accessibilityIdentifier("signin.clientAuth")
      Button("Skip for now") { model.skip() }
        .buttonStyle(LinkButtonStyle())
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("signin.skip")
    }
    .overlay {
      if model.isWorking { ProgressView().controlSize(.large) }
    }
  }
}
