//
//  ClientAuthViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Combine
import Foundation

/// Signing in with Portal, from the first tap to the code. Every button runs a use case, and the
/// screen shows how the last one went.
@MainActor
final class ClientAuthViewModel: ObservableObject {
  @Published var email = ""
  @Published var redirectLink = ""
  @Published var usesExternalBrowser = false
  /// The setup link that Portal sent, or a secret that was saved before.
  @Published var secret = ""
  @Published var code = ""
  @Published private(set) var needsCode = false
  @Published private(set) var state: AppState
  /// The use case that ran last.
  @Published private(set) var useCaseID: String?
  @Published private(set) var startedAt: Date?
  @Published private(set) var steps: [RunStep] = []
  @Published private(set) var record: RunRecord?

  /// Every use case of the group, to open one on its own.
  let list: FeatureGroupViewModel
  private let entries: [CatalogEntry]
  private let runner: UseCaseRunning
  private let router: AppRouter
  private var progress: RunProgress?

  init(
    list: FeatureGroupViewModel, entries: [CatalogEntry], flow: ClientAuthFlow, appState: AppStateStore,
    runner: UseCaseRunning, router: AppRouter
  ) {
    self.list = list
    self.entries = entries
    self.runner = runner
    self.router = router
    state = appState.state
    secret = entries.first { $0.id == Self.generate }?.inputs.first?.default ?? ""
    appState.$state.assign(to: &$state)
    flow.$codeStep.map { $0 != nil }.assign(to: &$needsCode)
    flow.$codeStep.compactMap { $0?.setupLink }.assign(to: &$secret)
    if let active = entries.lazy.compactMap({ runner.activeRun(of: $0.id) }).first { follow(active) }
  }

  private static let generate = "clientAuth.totp.generate"

  var isRunning: Bool { startedAt != nil && record == nil }
  var isSignedIn: Bool { state.account != .none }
  /// Why nobody can sign in here now.
  var problem: String? {
    isSignedIn ? nil : entries.first { $0.id == "clientAuth.google" }?.lockReason(in: state)
  }

  /// What an authenticator app scans. A secret alone isn't enough for that.
  var qrLink: String? { scannableTotpPayload(secret) }

  func sendMagicLink() { run("clientAuth.sendMagicLink", ["email": email]) }
  func signInWithGoogle() { run("clientAuth.google", browser) }
  func signInWithApple() { run("clientAuth.apple", browser) }
  func completeRedirect() { run("clientAuth.completeRedirect", ["redirectUrl": redirectLink]) }
  func generateCode() { run(Self.generate, ["secret": secret]) }
  func verifyCode() { run("clientAuth.totp.verify", ["code": code]) }

  func stop() { progress?.stopAfterThisStep() }

  /// Back to the app, signed in.
  func finish() { router.show(.home) }

  private var browser: [String: String] { ["browser": usesExternalBrowser ? "External browser" : "In the app"] }

  private func run(_ id: String, _ inputs: [String: String]) {
    guard let entry = entries.first(where: { $0.id == id }) else { return }
    follow(runner.start(entry, inputs: inputs))
  }

  private func follow(_ progress: RunProgress) {
    self.progress = progress
    useCaseID = progress.useCaseID
    startedAt = progress.startedAt
    progress.$steps.assign(to: &$steps)
    progress.$record.assign(to: &$record)
    Task { [weak self] in
      for await record in progress.$record.values {
        guard let record else { continue }
        self?.ended(record)
        return
      }
    }
  }

  private func ended(_ record: RunRecord) {
    list.load()
    guard record.useCaseID == Self.generate, let json = record.json?.hidden,
          let result = try? JSONDecoder().decode(GeneratedCode.self, from: Data(json.utf8)) else { return }
    code = result.code
  }

  private struct GeneratedCode: Decodable { let code: String }
}
