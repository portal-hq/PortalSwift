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
  /// The newest first, with those of earlier launches.
  @Published private(set) var runs: [SuiteRun] = []
  @Published private(set) var isRunning = false

  private let catalog: Catalog
  private let runner: UseCaseRunning
  private let session: SuiteSession
  private let appState: AppStateStore
  private let history: SuiteHistory
  private let inputs: (CatalogEntry) throws -> [String: String]
  private let config: () -> ConfigSnapshot
  private let log: AppLog

  init(
    catalog: Catalog,
    runner: UseCaseRunning,
    session: SuiteSession,
    appState: AppStateStore,
    history: SuiteHistory,
    inputs: @escaping (CatalogEntry) throws -> [String: String],
    config: @escaping () -> ConfigSnapshot,
    log: AppLog
  ) {
    self.catalog = catalog
    self.runner = runner
    self.session = session
    self.appState = appState
    self.history = history
    self.inputs = inputs
    self.config = config
    self.log = log
    runs = history.load().compactMap { SuiteRun($0, catalog: catalog, lastRecord: runner.lastRecord) }
    runs.filter(\.isInterrupted).forEach(settle)
  }

  func start(_ suite: Suite) -> SuiteRun { start(suite, catalog.parts(of: suite)) }

  /// Runs what didn't pass again, with new users. A journey runs from its start.
  func runFailuresAgain(of run: SuiteRun) -> SuiteRun {
    start(run.suite, catalog.parts(of: run.suite).compactMap { part in
      let failed = Set(run.failures.filter { $0.part == part.title }.map(\.entry.id))
      // Without its wallet, nothing in the part ran.
      if failed.isEmpty || failed.contains(CatalogEntry.createWallet) { return failed.isEmpty ? nil : part }
      return part.limited(to: failed.union(CatalogEntry.setUp))
    })
  }

  /// Goes on with a suite that was interrupted.
  func goOn(_ run: SuiteRun) {
    guard canGoOn(run) else { return }
    perform(parts(of: run), of: run)
  }

  /// Another environment or backup mode would mix two results, and a new version of the app can have
  /// other use cases.
  func canGoOn(_ run: SuiteRun) -> Bool {
    let now = config().options
    return run.isInterrupted && !isRunning && run.config.options.environment == now.environment && run.config.options.backupMode == now.backupMode
      && SuiteRun(suite: run.suite, parts: parts(of: run), config: run.config).cases.map(\.key) == run.cases.map(\.key)
  }

  /// The parts that a run has cases of.
  private func parts(of run: SuiteRun) -> [SuitePart] {
    catalog.parts(of: run.suite).compactMap { part in
      part.limited(to: Set(run.cases.filter { $0.part == part.title }.map(\.entry.id)))
    }
  }

  private func start(_ suite: Suite, _ parts: [SuitePart]) -> SuiteRun {
    let before = runs.first { $0.suite == suite && $0.hasEnded }
    let run = SuiteRun(suite: suite, parts: parts, config: config(), failedBefore: before.map { Set($0.failures.map(\.key)) })
    runs.insert(run, at: 0)
    perform(parts, of: run)
    return run
  }

  private func perform(_ parts: [SuitePart], of run: SuiteRun) {
    isRunning = true
    run.begin()
    save(run)
    log.write(.info, .app, "Suite \(run.suite.rawValue) started with \(run.cases.count - run.finished) cases")
    Task {
      // Every backup of this run uses the same password, and no other run knows it.
      let password = UUID().uuidString
      for part in parts {
        await perform(part, of: run, password: password)
      }
      session.useSDKOptions(nil)
      run.end()
      isRunning = false
      save(run)
      log.write(.info, .app, "Suite \(run.suite.rawValue) ended: \(run.summary)")
    }
  }

  private func save(_ run: SuiteRun) {
    do { try history.save(run) } catch { log.write(.error, .app, "Couldn't save the suite. \(error.displayMessage)") }
  }

  private func perform(_ part: SuitePart, of run: SuiteRun, password: String) async {
    let cases = run.cases.indices.filter { run.cases[$0].part == part.title }
    guard cases.contains(where: { run.cases[$0].ending == nil }) else { return }
    var blocker: String?
    if !run.isStopping {
      startOver(part, cases, run)
      blocker = await start(part)
    }
    for index in cases where run.cases[index].ending == nil {
      let entry = run.cases[index].entry
      let ending: SuiteCase.Ending
      if run.isStopping {
        ending = .init(skipped: "You stopped the suite")
      } else if let blocker {
        ending = .init(skipped: blocker)
      } else {
        ending = await perform(index, of: run, isJourney: part.isJourney, password: password)
      }
      run.cases[index].isRunning = false
      run.cases[index].ending = ending
      if ending.outcome != .passed, blocker == nil, part.isNeededByTheRest(entry) { blocker = "\(entry.title) didn't pass" }
      save(run)
    }
    let gotMoney = cases.contains { CatalogEntry.fromFaucet.contains(run.cases[$0].entry.id) && run.cases[$0].ending?.runID != nil }
    if gotMoney { await returnFunds(of: part) }
  }

  /// Everybody shares the faucet, so a user who is done gives back what is left, also after a failure.
  /// This isn't a case of the suite and never changes how it ended.
  private func returnFunds(of part: SuitePart) async {
    guard let entry = catalog.entry(CatalogEntry.returnFunds), let record = try? await perform(entry, password: "", typed: [:]),
          record.outcome != .passed else { return }
    log.write(.warn, .app, "Returning the test funds of \(part.title) didn't pass. \(record.reason?.hidden ?? "")")
  }

  /// The app can have closed in a use case that the rest of its part needs. That rest doesn't run any
  /// more, and a suite with nothing left to run is over.
  private func settle(_ run: SuiteRun) {
    for part in parts(of: run) {
      let cases = run.cases.indices.filter { run.cases[$0].part == part.title }
      guard let blocker = cases.map({ run.cases[$0] }).first(where: {
        $0.ending != nil && $0.outcome != .passed && part.isNeededByTheRest($0.entry)
      }) else { continue }
      for index in cases where run.cases[index].ending == nil {
        run.cases[index].ending = .init(skipped: "\(blocker.entry.title) didn't pass")
      }
    }
    guard run.finished == run.cases.count else { return }
    run.end()
    save(run)
  }

  /// A part that was interrupted goes on with a new user, who needs a wallet too. A journey can't go
  /// on in the middle.
  private func startOver(_ part: SuitePart, _ cases: [Int], _ run: SuiteRun) {
    for index in cases where part.isJourney || CatalogEntry.setUp.contains(run.cases[index].entry.id) {
      run.cases[index].ending = nil
    }
  }

  private func perform(_ index: Int, of run: SuiteRun, isJourney: Bool, password: String) async -> SuiteCase.Ending {
    let entry = run.cases[index].entry
    // Only some suites have a person at the phone.
    if entry.answer != nil, run.suite != .assisted { return .init(skipped: "Not run on a phone: a person has to tap something") }
    var typed: [String: String] = [:]
    if let person = entry.person {
      switch await run.ask(person, about: entry) {
      case .skip: return .init(skipped: run.isStopping ? "You stopped the suite" : "You skipped it")
      case let .goOn(text): if let name = person.types { typed[name] = text }
      }
    }
    run.cases[index].isRunning = true
    save(run)
    do {
      var ending = try await SuiteCase.Ending(perform(entry, password: password, typed: typed))
      // A read costs nothing and changes nothing, so one bad answer of a server gets a second chance.
      if !isJourney, entry.risk == .read, ending.outcome == .failed || ending.outcome == .blocked, !run.isStopping,
         try await perform(entry, password: password, typed: typed).outcome == .passed
      {
        ending.outcome = .flaky
      }
      return ending
    } catch {
      return .init(skipped: error.displayMessage)
    }
  }

  private func perform(_ entry: CatalogEntry, password: String, typed: [String: String]) async throws -> RunRecord {
    var inputs = try inputs(entry).merging(typed) { $1 }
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
