//
//  SanityViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Picks a suite and starts it.
@MainActor
final class SanityViewModel: ObservableObject {
  /// The suites a phone can run on its own. The others need the runner on a Mac.
  static let suites: [(suite: Suite, summary: String)] = [
    (.smoke, "Creates, backs up and recovers a wallet"),
    (.quick, "Every use case that costs nothing")
  ]

  @Published var suite = Suite.smoke
  @Published private(set) var runs: [SuiteRun] = []
  @Published private(set) var isRunning = false
  /// A suite signs up its own users, so it asks before it signs someone out.
  @Published var isAskingToSignOut = false
  @Published private(set) var isSignedIn = false

  let device = DeviceInfo.current
  private let suites: SuiteRunner
  private let router: AppRouter

  init(suites: SuiteRunner, appState: AppStateStore, router: AppRouter) {
    self.suites = suites
    self.router = router
    suites.$runs.assign(to: &$runs)
    suites.$isRunning.assign(to: &$isRunning)
    appState.$state.map { $0.account != .none }.assign(to: &$isSignedIn)
  }

  func start() {
    if isSignedIn { isAskingToSignOut = true } else { startNow() }
  }

  func startNow() { open(suites.start(suite)) }

  func open(_ run: SuiteRun) { router.open(.suiteRun(run.id)) }
}
