//
//  SuiteRunner.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Signs users up and out for a suite. Tests replace it with a fake.
@MainActor
protocol SuiteSession {
  func signUp(username: String, isAccountAbstracted: Bool) async throws
  func signOut()
  /// The SDK options of the next user. `nil` for the ones the person has set.
  func useSDKOptions(_ settings: Journey.Settings?)
}

extension SessionStore: SuiteSession {}

/// Runs a suite on the device itself: the same use cases, through the same runner, as by hand.
/// Like a single run, a suite goes on when its screen is closed.
@MainActor
final class SuiteRunner: ObservableObject {
  /// The suites that ran since the app was opened, the newest first.
  @Published private(set) var runs: [SuiteRun] = []
  @Published private(set) var isRunning = false

  private let catalog: Catalog
  private let runner: UseCaseRunning
  private let session: SuiteSession
  private let appState: AppStateStore
  private let inputs: (CatalogEntry) throws -> [String: String]
  private let config: () -> ConfigSnapshot
  private let log: AppLog

  init(
    catalog: Catalog,
    runner: UseCaseRunning,
    session: SuiteSession,
    appState: AppStateStore,
    inputs: @escaping (CatalogEntry) throws -> [String: String],
    config: @escaping () -> ConfigSnapshot,
    log: AppLog
  ) {
    self.catalog = catalog
    self.runner = runner
    self.session = session
    self.appState = appState
    self.inputs = inputs
    self.config = config
    self.log = log
  }

  func start(_ suite: Suite) -> SuiteRun {
    let parts = catalog.parts(of: suite)
    let run = SuiteRun(suite: suite, parts: parts, config: config())
    runs.insert(run, at: 0)
    isRunning = true
    log.write(.info, .app, "Suite \(suite.rawValue) started with \(run.cases.count) cases")
    Task {
      // Every backup of this run uses the same password, and no other run knows it.
      let password = UUID().uuidString
      for part in parts {
        await perform(part, of: run, password: password)
      }
      session.useSDKOptions(nil)
      run.endedAt = Date()
      isRunning = false
      log.write(.info, .app, "Suite \(suite.rawValue) ended: \(run.summary)")
    }
    return run
  }

  private func perform(_ part: SuitePart, of run: SuiteRun, password: String) async {
    let cases = run.cases.indices.filter { run.cases[$0].part == part.title }
    var blocker = run.isStopping ? nil : await start(part)
    for index in cases {
      let entry = run.cases[index].entry
      if let reason = run.isStopping ? "You stopped the suite" : blocker {
        run.cases[index].state = .skipped(reason)
        continue
      }
      // Only some suites have a person at the phone.
      if entry.answer != nil, run.suite != .assisted {
        run.cases[index].state = .skipped("Not run on a phone: a person has to tap something")
        continue
      }
      run.cases[index].state = .running
      do {
        let record = try await perform(entry, password: password)
        run.cases[index].state = .ended(record)
        let isNeededByTheRest = part.isJourney || entry.id == CatalogEntry.createWallet
        if record.outcome != .passed, isNeededByTheRest { blocker = "\(entry.title) didn't pass" }
      } catch {
        run.cases[index].state = .skipped(error.displayMessage)
      }
    }
  }

  private func perform(_ entry: CatalogEntry, password: String) async throws -> RunRecord {
    var inputs = try inputs(entry)
    for input in entry.inputs where input.type == .secret {
      inputs[input.name] = password
    }
    return try await runner.start(entry, inputs: inputs).end()
  }

  /// Signs a new user up. Returns the reason if the part can't run.
  private func start(_ part: SuitePart) async -> String? {
    // The names of the prepared users are never in the app.
    if let role = part.role { return "Not run on a phone: needs the \(role) user" }
    if part.needsTwoUsers { return "Not run on a phone: needs two users" }
    session.signOut()
    session.useSDKOptions(part.settings)
    guard part.needsSignUp else { return nil }
    let day = Date().formatted(.verbatim("\(month: .twoDigits)\(day: .twoDigits)", timeZone: .current, calendar: .current))
    let username = "sanity-ios-\(day)-\(UUID().uuidString.prefix(6).lowercased())"
    do {
      try await session.signUp(username: username, isAccountAbstracted: part.isAccountAbstracted)
      // Nothing can be decided until the SDK has said if there is a wallet.
      for await state in appState.$state.values where !state.isLoading {
        break
      }
      return nil
    } catch {
      log.write(.error, .app, "Couldn't sign up. \(error.displayType): \(error.displayMessage)")
      return "Sign-up failed: \(error.displayMessage)"
    }
  }
}
