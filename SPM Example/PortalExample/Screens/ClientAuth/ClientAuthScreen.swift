//
//  ClientAuthScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI
import UIKit

struct ClientAuthScreen: View {
  @StateObject private var model: ClientAuthViewModel
  @State private var isShowingQR = false

  init(model: @autoclosure @escaping () -> ClientAuthViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    AppScreen(title: "Portal sign-in") {
      BackButton()
    } pinned: {
      if let id = model.useCaseID {
        RunStatusStrip(id: "usecase.\(id)", record: model.record, startedAt: model.startedAt, steps: model.steps.count, idleText: "")
      }
    } content: {
      ScreenTitle(title: "Sign in with Portal", subtitle: "Magic link, Google or Apple, then a TOTP code.")
      if model.isSignedIn {
        Button("Back to the app") { model.finish() }
          .buttonStyle(PrimaryButtonStyle())
          .accessibilityIdentifier("usecase.clientAuth.done")
      }
      if let problem = model.problem {
        Notice(tone: .attention, title: "You can't sign in here now", message: problem)
      }
      if let reason = model.record?.reason, model.record?.outcome != .passed {
        Notice(tone: .danger, title: model.record?.outcome.title ?? "", message: reason.hidden)
      }
      if model.isRunning {
        Button("Stop") { model.stop() }
          .buttonStyle(SecondaryButtonStyle())
          .accessibilityIdentifier("clientAuth.stop")
      }
      Group {
        waysToSignIn.disabled(model.isSignedIn)
        codes
      }
      .disabled(model.isRunning)
      if !model.steps.isEmpty { StepsCard(steps: model.steps, id: "usecase.\(model.useCaseID ?? "")") }
      SectionTitle(text: "Each step on its own")
      UseCaseList(model: model.list)
    }
    .sheet(isPresented: $isShowingQR) { TotpQRSheet(link: model.qrLink ?? "") }
  }

  @ViewBuilder private var waysToSignIn: some View {
    LabeledField(label: "Email", text: $model.email, id: "usecase.clientAuth.sendMagicLink.input.email")
      .keyboardType(.emailAddress)
    Button("Send magic link") { model.sendMagicLink() }
      .buttonStyle(PrimaryButtonStyle())
      .disabled(model.email.isEmpty)
      .accessibilityIdentifier("usecase.clientAuth.sendMagicLink.run")
    HStack(spacing: PortalSpace.m) {
      Button("Sign in with Google") { model.signInWithGoogle() }
        .accessibilityIdentifier("usecase.clientAuth.google.run")
      Button("Sign in with Apple") { model.signInWithApple() }
        .accessibilityIdentifier("usecase.clientAuth.apple.run")
    }
    .buttonStyle(SecondaryButtonStyle())
    Card {
      ToggleRow(title: "Use external browser", isOn: $model.usesExternalBrowser)
        .accessibilityIdentifier("clientAuth.externalBrowser")
    }
    LabeledField(label: "Redirect link", text: $model.redirectLink, id: "usecase.clientAuth.completeRedirect.input.redirectUrl")
    Button("Complete redirect") { model.completeRedirect() }
      .buttonStyle(SecondaryButtonStyle())
      .disabled(model.redirectLink.isEmpty)
      .accessibilityIdentifier("usecase.clientAuth.completeRedirect.run")
  }

  @ViewBuilder private var codes: some View {
    SectionTitle(text: model.needsCode ? "TOTP. This sign-in needs a code" : "TOTP")
    Card {
      TextInputRow(label: "Secret or setup link", text: $model.secret, isCode: true)
        .accessibilityIdentifier("usecase.clientAuth.totp.generate.input.secret")
      RowDivider()
      TextInputRow(label: "Code", text: $model.code, isCode: true)
        .accessibilityIdentifier("usecase.clientAuth.totp.verify.input.code")
      if let secret = extractTotpSecret(model.secret) {
        RowDivider()
        Button { UIPasteboard.general.string = secret } label: { NavigationRow(title: "Copy secret", hasArrow: false) {} }
          .accessibilityIdentifier("usecase.clientAuth.totp.copySecret.run")
      }
      if let link = model.qrLink {
        RowDivider()
        Button { UIPasteboard.general.string = link } label: { NavigationRow(title: "Copy setup link", hasArrow: false) {} }
          .accessibilityIdentifier("usecase.clientAuth.totp.copyLink.run")
        RowDivider()
        Button { isShowingQR = true } label: { NavigationRow(title: "Show QR") {} }
          .accessibilityIdentifier("usecase.clientAuth.totp.showQr.run")
      }
    }
    HStack(spacing: PortalSpace.m) {
      Button("Generate code") { model.generateCode() }
        .accessibilityIdentifier("usecase.clientAuth.totp.generate.run")
      Button("Verify code") { model.verifyCode() }
        .disabled(!model.needsCode)
        .accessibilityIdentifier("usecase.clientAuth.totp.verify.run")
    }
    .buttonStyle(SecondaryButtonStyle())
  }
}
