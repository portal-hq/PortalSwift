//
//  SuiteRunnerTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

import Combine
@testable import PortalExample
import XCTest

@MainActor
final class SuiteRunnerTests: XCTestCase {
  private let appState = AppStateStore()
  private let runner = SuiteFakeRunner()
  private let session = FakeSuiteSession()
  private let history = SuiteHistory(folder: .temporaryDirectory.appendingPathComponent(UUID().uuidString))
  private var config = ConfigSnapshot.sample
  private let log = FakeLog()

  /// Each one is a new launch of the app.
  private func suites() throws -> SuiteRunner {
    let spec = try ExampleSpec(bundle: .main)
    session.appState = appState
    return SuiteRunner(
      catalog: spec.catalog, runner: runner, session: session, appState: appState, history: history,
      inputs: { try spec.defaultInputs(for: $0, environment: .staging) }, config: { [unowned self] in config }, log: log
    )
  }

  private func finish(_ suites: SuiteRunner) async {
    for await isRunning in suites.$isRunning.values where !isRunning {
      return
    }
  }

  func testQuickSplitsTheUseCasesBetweenItsUsers() throws {
    let parts = try ExampleSpec(bundle: .main).catalog.parts(of: .quick)
    XCTAssertEqual(parts.map(\.title), ["Normal account", "Smart account", "Read user"])
    XCTAssertEqual(parts.prefix(2).map { $0.entries.first?.id }, ["wallet.create", "wallet.create"])
    XCTAssertTrue(parts[0].entries.contains { $0.id == "signing.signTransaction" })
    XCTAssertTrue(parts[1].entries.contains { $0.id == "signing.signUserOperation" })
    XCTAssertTrue(parts[2].entries.allSatisfy { $0.role == "read" })
  }

  /// The whole journey needs the user that one of its use cases needs.
  func testAJourneyNeedsTheUserOfItsUseCases() throws {
    let journeys = try ExampleSpec(bundle: .main).catalog.parts(of: .full).filter(\.isJourney)
    XCTAssertEqual(journeys.filter { $0.role != nil }.map(\.title), ["J5 Noah in and out"])
    XCTAssertEqual(journeys.first { $0.title == "J5 Noah in and out" }?.role, "noah")
  }

  func testFullAlsoRunsQuickAndFundsTheUserThatSpends() throws {
    let part = try XCTUnwrap(ExampleSpec(bundle: .main).catalog.parts(of: .full).first { $0.title == "Normal account" })
    let ids = part.entries.map(\.id)
    XCTAssertEqual(ids.prefix(2), ["wallet.create", "send.fundWallet"])
    XCTAssertTrue(ids.contains("signing.ethSign"))
    XCTAssertTrue(ids.contains("send.asset"))
    XCTAssertEqual(ids.count, Set(ids).count)
  }

  /// The name of a prepared user is never in the app, so its cases need the Mac.
  func testThePartOfAPreparedUserIsNotRun() async throws {
    let suites = try suites()
    let run = suites.start(.quick)
    await finish(suites)
    let prepared = run.cases.filter { $0.entry.role != nil }
    XCTAssertFalse(prepared.isEmpty)
    XCTAssertEqual(Set(prepared.map { $0.ending?.reason?.hidden }), ["Not run on a phone: needs the read user"])
  }

  /// Nobody is there to tap Approve, and the run would wait until its time is up.
  func testACaseThatWaitsForAPersonIsNotRun() async throws {
    let suites = try suites()
    let run = suites.start(.quick)
    await finish(suites)
    let waiting = run.cases.filter { $0.entry.answer != nil }
    XCTAssertFalse(waiting.isEmpty)
    XCTAssertEqual(Set(waiting.map { $0.ending?.reason?.hidden }), ["Not run on a phone: a person has to tap something"])
    XCTAssertFalse(runner.started.contains { id in waiting.contains { $0.entry.id == id } })
  }

  /// The others need a prepared user, or a person who taps something.
  private func isRunnable(_ entry: CatalogEntry) -> Bool { entry.role == nil && entry.answer == nil }

  func testADelegationNeedsTheMac() async throws {
    let suites = try suites()
    let run = suites.start(.full)
    await finish(suites)
    let delegations = run.cases.filter { $0.part == "J3 Delegation on EVM" }
    XCTAssertFalse(delegations.isEmpty)
    XCTAssertEqual(Set(delegations.map { $0.ending?.reason?.hidden }), ["Not run on a phone: needs two users"])
  }

  func testRunsEveryCaseWithANewUserForEachPart() async throws {
    let suites = try suites()
    let run = suites.start(.quick)
    await finish(suites)
    XCTAssertEqual(run.finished, run.cases.count)
    XCTAssertTrue(run.cases.allSatisfy { $0.outcome == (isRunnable($0.entry) ? .passed : .notRun) })
    XCTAssertEqual(session.signUps.map(\.isAccountAbstracted), [false, true])
    XCTAssertEqual(Set(session.signUps.map(\.username)).count, 2)
    XCTAssertTrue(session.signUps.allSatisfy { $0.username.hasPrefix("sanity-ios-") })
  }

  /// Signing up answers before the SDK knows if there is a wallet.
  func testNothingStartsWhileTheWalletIsLoading() async throws {
    let suites = try suites()
    runner.onStart = { [appState] in XCTAssertFalse(appState.state.isLoading) }
    _ = suites.start(.smoke)
    await finish(suites)
    XCTAssertFalse(runner.started.isEmpty)
  }

  func testAJourneyEndsAtTheFirstCaseThatDoesNotPass() async throws {
    runner.outcomes = ["backup.password.backup": .failed]
    let suites = try suites()
    let run = suites.start(.smoke)
    await finish(suites)
    let notReached = run.cases.count - 4
    XCTAssertEqual(run.cases.map(\.outcome), [.passed, .passed, .passed, .failed] + Array(repeating: .notRun, count: notReached))
    XCTAssertEqual(run.cases.last?.ending?.reason?.hidden, "Back up with password didn't pass")
    XCTAssertEqual(run.summary, "3 passed, \(notReached) not run, 1 failed")
    XCTAssertEqual(run.tone, .danger)
  }

  // MARK: - The faucet's money

  func testAUserGivesBackWhatIsLeftAlsoAfterAFailure() async throws {
    runner.outcomes = ["api.getAssets.evm": .failed]
    _ = try await smoke()
    XCTAssertEqual(runner.started.suffix(2), ["api.getAssets.evm", "send.returnFunds"])
  }

  func testAUserWhoGotNothingGivesNothingBack() async throws {
    runner.outcomes = ["backup.password.backup": .failed]
    _ = try await smoke()
    XCTAssertFalse(runner.started.contains("send.returnFunds"))
  }

  func testMoneyThatStaysOnlyLeavesAWarning() async throws {
    runner.outcomes = ["send.returnFunds": .failed]
    let run = try await smoke()
    XCTAssertEqual(run.summary, "\(run.cases.count) passed")
    XCTAssertEqual(log.lines.filter { $0.level == .warn }.count, 1)
  }

  private func smoke() async throws -> SuiteRun {
    let suites = try suites()
    let run = suites.start(.smoke)
    await finish(suites)
    return run
  }

  /// The options of a journey belong to its user, and the person gets their own back at the end.
  func testAJourneySetsItsOwnSDKOptions() async throws {
    let suites = try suites()
    _ = suites.start(.full)
    await finish(suites)
    let chosen = try ExampleSpec(bundle: .main).catalog.parts(of: .full).compactMap(\.settings)
    XCTAssertFalse(chosen.isEmpty)
    XCTAssertEqual(session.settings.compactMap { $0 }, chosen)
    XCTAssertEqual(session.settings.last, .some(nil))
  }

  func testUseCasesOnTheirOwnGoOnAfterAFailure() async throws {
    runner.outcomes = ["signing.ethSign": .failed]
    let suites = try suites()
    let run = suites.start(.quick)
    await finish(suites)
    XCTAssertEqual(run.cases.filter { $0.outcome == .failed }.map(\.entry.id), ["signing.ethSign"])
    XCTAssertFalse(run.cases.contains { $0.outcome == .notRun && isRunnable($0.entry) })
  }

  func testAFailedSignUpSkipsThatUsersCases() async throws {
    session.error = URLError(.notConnectedToInternet)
    let suites = try suites()
    let run = suites.start(.smoke)
    await finish(suites)
    XCTAssertEqual(run.results.map(\.outcome), [.notRun])
    XCTAssertTrue(runner.started.isEmpty)
    XCTAssertTrue(run.cases[0].ending?.reason?.hidden.hasPrefix("Sign-up failed") == true)
  }

  func testStoppingLeavesTheOtherCasesOut() async throws {
    let suites = try suites()
    var run: SuiteRun?
    runner.onStart = { run?.stop() }
    run = suites.start(.quick)
    await finish(suites)
    XCTAssertEqual(run?.cases.first?.outcome, .passed)
    XCTAssertEqual(run?.cases.dropFirst().allSatisfy { $0.outcome == .notRun }, true)
    XCTAssertEqual(session.signUps.count, 1)
  }

  func testOnePasswordIsUsedForTheWholeRun() async throws {
    let suites = try suites()
    _ = suites.start(.smoke)
    await finish(suites)
    let first = Set(runner.inputs.compactMap { $0["password"] })
    XCTAssertEqual(first.count, 1)
    XCTAssertGreaterThanOrEqual(first.first?.count ?? 0, UseCaseViewModel.shortestSecret)
    _ = suites.start(.smoke)
    await finish(suites)
    XCTAssertEqual(Set(runner.inputs.compactMap { $0["password"] }).count, 2, "The next run has its own")
  }

  func testTheReportNamesWhatWentWrongFirst() async throws {
    runner.outcomes = ["signing.personalSign": .failed]
    let suites = try suites()
    let run = suites.start(.quick)
    await finish(suites)
    let text = SanityReport(run: run, visibility: .init(showsSensitive: false, showsSDKDebug: false)).text
    let failed = try XCTUnwrap(text.range(of: "- signing.personalSign: "))
    let passed = try XCTUnwrap(text.range(of: "- wallet.create: "))
    XCTAssertLessThan(failed.lowerBound, passed.lowerBound)
    XCTAssertTrue(text.contains("1 failed"))
    XCTAssertFalse(text.contains("ada-lovelace"))
  }

  // MARK: - A second try

  func testAReadThatPassesOnTheSecondTryIsFlaky() async throws {
    runner.failsOnce = ["blockaid.scanUrl", "backup.password.backup"]
    let suites = try suites()
    let quick = suites.start(.quick)
    await finish(suites)
    XCTAssertEqual(quick.results.map(\.title), ["Flaky", "Not run", "Passed"])
    XCTAssertEqual(quick.cases.first { $0.outcome == .flaky }?.entry.id, "blockaid.scanUrl")
    XCTAssertEqual(quick.tone, .attention, "Only a suite where every case passed counts as passed")

    let smoke = suites.start(.smoke)
    await finish(suites)
    XCTAssertEqual(smoke.cases.first { $0.entry.id == "backup.password.backup" }?.outcome, .failed, "A journey gets no second try")
  }

  func testRunsOnlyWhatFailedAgain() async throws {
    runner.outcomes = ["signing.ethSign": .failed]
    let suites = try suites()
    let first = suites.start(.quick)
    await finish(suites)
    XCTAssertEqual(first.results.map(\.title), ["Failed", "Not run", "Passed"], "There is no earlier run to compare it with")

    let second = suites.runFailuresAgain(of: first)
    await finish(suites)
    XCTAssertEqual(second.cases.map(\.entry.id), ["wallet.create", "signing.ethSign"])
    XCTAssertEqual(second.results.map(\.title), ["Failed last time too", "Passed"])

    runner.outcomes = ["signing.rawSign": .failed]
    let third = suites.start(.quick)
    await finish(suites)
    XCTAssertEqual(third.results.first?.title, "Failed, new since the last run")
  }

  func testAFailedJourneyRunsAgainFromItsStart() async throws {
    runner.outcomes = ["backup.password.recover": .failed]
    let suites = try suites()
    let first = suites.start(.smoke)
    await finish(suites)
    runner.outcomes = [:]
    let second = suites.runFailuresAgain(of: first)
    await finish(suites)
    XCTAssertEqual(second.cases.map(\.entry.id), first.cases.map(\.entry.id))
    XCTAssertEqual(second.results.map(\.title), ["Passed"])
  }

  // MARK: - A person at the phone

  /// Answers every pause of a run.
  private func answer(_ run: SuiteRun, _ choose: @escaping (SuiteRun.Pause) -> SuiteRun.Answer) -> AnyCancellable {
    run.$pause.receive(on: DispatchQueue.main).sink { pause in
      guard let pause else { return }
      pause.answer(choose(pause))
      pause.answer(.skip)
    }
  }

  func testTheAssistedSuiteWaitsForThePerson() async throws {
    let suites = try suites()
    let run = suites.start(.assisted)
    var asked: [String] = []
    let answers = answer(run) {
      asked.append($0.entry.id)
      return .goOn(typed: $0.person.types == nil ? "" : "me@example.com")
    }
    await finish(suites)
    answers.cancel()
    XCTAssertTrue(asked.contains("backup.passkey.backup"))
    XCTAssertFalse(asked.contains("wallet.create"))
    XCTAssertEqual(runner.inputs.compactMap { $0["email"] }.filter { !$0.isEmpty }, ["me@example.com"])
    XCTAssertTrue(runner.started.contains("dapp.browser"))
    XCTAssertEqual(run.results.map(\.title), ["Passed"])
  }

  func testThePersonCanSkipACase() async throws {
    let suites = try suites()
    let run = suites.start(.assisted)
    let answers = answer(run) { $0.entry.id == "backup.passkey.backup" ? .skip : .goOn(typed: "x") }
    await finish(suites)
    answers.cancel()
    let journey = run.cases.filter { $0.part.hasPrefix("B9") }
    XCTAssertEqual(journey.first { $0.entry.id == "backup.passkey.backup" }?.ending?.reason?.hidden, "You skipped it")
    XCTAssertEqual(journey.last?.ending?.reason?.hidden, "Back up with a passkey didn't pass")
  }

  func testStoppingEndsThePause() async throws {
    let suites = try suites()
    let run = suites.start(.assisted)
    for await pause in run.$pause.values where pause != nil {
      break
    }
    run.stop()
    await finish(suites)
    XCTAssertNil(run.pause)
    XCTAssertEqual(run.cases.last?.ending?.reason?.hidden, "You stopped the suite")
  }

  // MARK: - The next launch

  /// A suite that the app closed on, after `count` cases passed.
  private func interrupted(_ suite: Suite, after count: Int, isRunning: Bool = false) throws -> SuiteRun {
    let run = try SuiteRun(suite: suite, parts: ExampleSpec(bundle: .main).catalog.parts(of: suite), config: config)
    for index in 0 ..< count {
      run.cases[index].ending = .init(.sample(.passed))
    }
    run.cases[count].isRunning = isRunning
    try history.save(run)
    return run
  }

  func testAReportOutlivesTheAppWithoutItsSensitiveValues() async throws {
    config = .sample(user: MaskedText(parts: [.init(text: "ada-lovelace", isSensitive: true)]))
    runner.outcomes = ["signing.ethSign": .failed]
    let before = try suites()
    let run = before.start(.quick)
    await finish(before)
    let after = try XCTUnwrap(suites().runs.first)
    XCTAssertEqual(after.id, run.id)
    XCTAssertEqual(after.summary, run.summary)
    XCTAssertFalse(after.isInterrupted)
    let text = SanityReport(run: after, visibility: .init(showsSensitive: true, showsSDKDebug: false)).text
    XCTAssertFalse(text.contains("ada-lovelace"))
  }

  func testAnInterruptedSuiteGoesOnWithANewUser() async throws {
    let done = try interrupted(.quick, after: 3)
    let suites = try suites()
    let run = try XCTUnwrap(suites.runs.first)
    XCTAssertTrue(run.isInterrupted)
    XCTAssertTrue(suites.canGoOn(run))
    suites.goOn(run)
    await finish(suites)
    XCTAssertEqual(run.finished, run.cases.count)
    XCTAssertEqual(runner.started.first, "wallet.create", "The new user needs a wallet too")
    XCTAssertFalse(runner.started.contains(done.cases[2].entry.id))
    XCTAssertFalse(suites.canGoOn(run))
  }

  func testAJourneyThatWasInTheMiddleStartsAgain() async throws {
    _ = try interrupted(.smoke, after: 4)
    let suites = try suites()
    suites.goOn(suites.runs[0])
    await finish(suites)
    XCTAssertEqual(runner.started, suites.runs[0].cases.map(\.entry.id) + ["send.returnFunds"])
  }

  func testTheCaseThatTheAppDidNotSurviveIsACrash() throws {
    let done = try interrupted(.smoke, after: 4, isRunning: true)
    runner.last = .sample(.crashed)
    let run = try suites().runs[0]
    XCTAssertEqual(run.cases[4].outcome, .crashed)
    XCTAssertEqual(run.cases.last?.ending?.reason?.hidden, "\(done.cases[4].entry.title) didn't pass")
    XCTAssertEqual(run.results.first?.title, "Crashed")
    XCTAssertTrue(run.hasEnded, "Its only journey is over, so there is nothing to go on with")
    XCTAssertTrue(try suites().runs[0].hasEnded, "It is saved like that")
  }

  func testTheRestGoesOnAfterACrash() async throws {
    let done = try interrupted(.quick, after: 3, isRunning: true)
    runner.last = .sample(.crashed)
    let suites = try suites()
    let run = suites.runs[0]
    XCTAssertTrue(run.isInterrupted)
    suites.goOn(run)
    await finish(suites)
    XCTAssertEqual(run.cases[3].outcome, .crashed)
    XCTAssertFalse(runner.started.contains(done.cases[3].entry.id), "It isn't tried again")
    XCTAssertEqual(run.finished, run.cases.count)
    XCTAssertTrue(runner.started.contains(run.cases[4].entry.id))
  }

  func testASuiteDoesNotGoOnWithOtherSettings() throws {
    _ = try interrupted(.smoke, after: 2)
    var options = AppOptions()
    options.backupMode = options.backupMode == .portalManaged ? .selfManaged : .portalManaged
    config = .sample(options: options)
    let suites = try suites()
    XCTAssertFalse(suites.canGoOn(suites.runs[0]))
  }

  // MARK: - The drills

  /// The proof that each kind of failure is reported as what it is.
  func testEveryDrillEndsAsItShould() async throws {
    let expected: [String: RunOutcome] = [
      "qa.drill.brokenCall": .failed, "qa.drill.wrongResult": .failed, "qa.drill.hang": .failed, "qa.drill.partnerDown": .blocked
    ]
    XCTAssertEqual(Set(Drill.all.map(\.id)), Set(expected.keys))
    for drill in Drill.all {
      let record = try await run(drill, in: AppState())
      XCTAssertEqual(record.outcome, expected[drill.id], drill.id)
      if drill.id == "qa.drill.hang" { XCTAssertEqual(record.reason?.hidden, "Timed out after 3 s") }
    }
  }
}

@MainActor
final class FakeSuiteSession: SuiteSession {
  private(set) var signUps: [(username: String, isAccountAbstracted: Bool)] = []
  var error: Error?
  weak var appState: AppStateStore?

  func signUp(username: String, isAccountAbstracted: Bool) async throws {
    if let error { throw error }
    signUps.append((username, isAccountAbstracted))
    appState?.state = AppState(account: .demoUser, isLoading: true)
    Task {
      try? await Task.sleep(nanoseconds: 20_000_000)
      appState?.state.isLoading = false
    }
  }

  func signOut() { appState?.state = AppState() }

  private(set) var settings: [Journey.Settings?] = []
  func useSDKOptions(_ settings: Journey.Settings?) { self.settings.append(settings) }
}

/// Ends every run at once, as `outcomes` says.
@MainActor
final class SuiteFakeRunner: UseCaseRunning {
  var outcomes: [String: RunOutcome] = [:]
  var failsOnce: Set<String> = []
  var last: RunRecord?
  var onStart: () -> Void = {}
  private(set) var started: [String] = []
  private(set) var inputs: [[String: String]] = []
  let isBusy = false

  func start(_ entry: CatalogEntry, inputs: [String: String]) -> RunProgress {
    started.append(entry.id)
    self.inputs.append(inputs)
    onStart()
    let progress = RunProgress(useCaseID: entry.id)
    let record = RunRecord.sample(failsOnce.remove(entry.id) == nil ? outcomes[entry.id] ?? .passed : .failed)
    history.append(record)
    progress.finish(record)
    return progress
  }

  func activeRun(of _: String) -> RunProgress? { nil }
  func lastRecord(of _: String) -> RunRecord? { last }
  func record(_ id: UUID) -> RunRecord? { history.first { $0.id == id } }
  private(set) var history: [RunRecord] = []
}
