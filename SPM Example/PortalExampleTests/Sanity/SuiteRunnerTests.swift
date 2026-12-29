//
//  SuiteRunnerTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class SuiteRunnerTests: XCTestCase {
  private let appState = AppStateStore()
  private let runner = SuiteFakeRunner()
  private let session = FakeSuiteSession()

  private func suites() throws -> SuiteRunner {
    let spec = try ExampleSpec(bundle: .main)
    session.appState = appState
    return SuiteRunner(
      catalog: spec.catalog, runner: runner, session: session, appState: appState,
      inputs: { try spec.defaultInputs(for: $0, environment: .staging) }, config: { .sample }, log: FakeLog()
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
    XCTAssertEqual(Set(prepared.map { $0.reason?.hidden }), ["Not run on a phone: needs the read user"])
  }

  /// Nobody is there to tap Approve, and the run would wait until its time is up.
  func testACaseThatWaitsForAPersonIsNotRun() async throws {
    let suites = try suites()
    let run = suites.start(.quick)
    await finish(suites)
    let waiting = run.cases.filter { $0.entry.answer != nil }
    XCTAssertFalse(waiting.isEmpty)
    XCTAssertEqual(Set(waiting.map { $0.reason?.hidden }), ["Not run on a phone: a person has to tap something"])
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
    XCTAssertEqual(Set(delegations.map { $0.reason?.hidden }), ["Not run on a phone: needs two users"])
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
    XCTAssertEqual(run.cases.map(\.outcome), [.passed, .passed, .passed, .failed, .notRun, .notRun, .notRun, .notRun, .notRun])
    XCTAssertEqual(run.cases.last?.reason?.hidden, "Back up with password didn't pass")
    XCTAssertEqual(run.summary, "3 passed, 5 not run, 1 failed")
    XCTAssertEqual(run.tone, .danger)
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
    XCTAssertTrue(run.cases[0].reason?.hidden.hasPrefix("Sign-up failed") == true)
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
  var onStart: () -> Void = {}
  private(set) var started: [String] = []
  private(set) var inputs: [[String: String]] = []
  let isBusy = false

  func start(_ entry: CatalogEntry, inputs: [String: String]) -> RunProgress {
    started.append(entry.id)
    self.inputs.append(inputs)
    onStart()
    let progress = RunProgress(useCaseID: entry.id)
    progress.finish(.sample(outcomes[entry.id] ?? .passed))
    return progress
  }

  func activeRun(of _: String) -> RunProgress? { nil }
  func lastRecord(of _: String) -> RunRecord? { nil }
  func record(_: UUID) -> RunRecord? { nil }
}
