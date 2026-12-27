//
//  SettingsViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

@MainActor
final class SettingsViewModel: ObservableObject {
  @Published private(set) var state = AppState()
  @Published private(set) var problem: String?

  let device = DeviceInfo.current
  let build: BuildInfo
  private let settings: AppSettings
  private let session: SessionStore
  private let runner: UseCaseRunning
  private let router: AppRouter

  init(
    settings: AppSettings, session: SessionStore, appState: AppStateStore, runner: UseCaseRunning, router: AppRouter, build: BuildInfo
  ) {
    self.settings = settings
    self.session = session
    self.runner = runner
    self.router = router
    self.build = build
    appState.$state.assign(to: &$state)
  }

  var isSignedIn: Bool { state.account != .none }

  /// The kind of account that is signed in, or the kind the next sign-up creates.
  var isAccountAbstracted: Bool { isSignedIn ? state.isAccountAbstracted : settings.options.isAccountAbstracted }

  var sdkVersion: String {
    "\(build.sdkVersion) (\(build.sdkCommit)\(build.sdkHasUncommittedChanges ? ", changed" : ""))"
  }

  /// An option that `Portal` is created with.
  func portalOption<Value>(_ option: WritableKeyPath<AppOptions, Value>) -> Binding<Value> {
    Binding { self.settings.options[keyPath: option] } set: { self.change(option, to: $0) }
  }

  func deleteKeychain() { router.open(.useCase("wallet.deleteKeychain")) }

  private func change<Value>(_ option: WritableKeyPath<AppOptions, Value>, to value: Value) {
    // A run keeps using the `Portal` it started with, so the two would no longer match.
    guard !runner.isBusy else {
      problem = "A use case is running. Try again when it has ended."
      return
    }
    do {
      try session.setPortalOption(option, to: value)
      problem = nil
    } catch {
      problem = error.displayMessage
    }
  }
}
