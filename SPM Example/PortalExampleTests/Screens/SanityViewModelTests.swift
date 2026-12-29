//
//  SanityViewModelTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class SanityViewModelTests: XCTestCase {
  private let appState = AppStateStore()
  private let runner = SuiteFakeRunner()
  private let session = FakeSuiteSession()
  private let router = AppRouter()

  private func suites() throws -> SuiteRunner {
    let spec = try ExampleSpec(bundle: .main)
    session.appState = appState
    return SuiteRunner(
      catalog: spec.catalog, runner: runner, session: session, appState: appState,
      history: SuiteHistory(folder: .temporaryDirectory.appendingPathComponent(UUID().uuidString)),
      inputs: { try spec.defaultInputs(for: $0, environment: .staging) }, config: { .sample }, log: FakeLog()
    )
  }

  func testStartOpensTheRun() throws {
    let model = try SanityViewModel(suites: suites(), appState: appState, router: router)
    model.start()
    let run = try XCTUnwrap(model.runs.first)
    XCTAssertTrue(model.isRunning)
    XCTAssertEqual(router.path, [.suiteRun(run.id)])
  }

  func testAsksBeforeItSignsSomeoneOut() throws {
    appState.state = .ready
    let model = try SanityViewModel(suites: suites(), appState: appState, router: router)
    model.start()
    XCTAssertTrue(model.isAskingToSignOut)
    XCTAssertTrue(model.runs.isEmpty)
    model.startNow()
    XCTAssertEqual(model.runs.count, 1)
  }

  func testShowsTheCasesByUserAndOpensTheirRuns() async throws {
    let suites = try suites()
    let run = suites.start(.quick)
    let model = SuiteRunViewModel(run: run, suites: suites, runner: runner, router: router)
    XCTAssertEqual(model.parts.map(\.title), ["Normal account", "Smart account", "Read user"])
    XCTAssertEqual(model.parts.flatMap(\.cases).count, run.cases.count)

    model.open(run.cases[0])
    XCTAssertFalse(model.canOpen(run.cases[0]))
    XCTAssertTrue(router.path.isEmpty, "There is nothing to open before the case has run")
    for await isRunning in suites.$isRunning.values where !isRunning {
      break
    }
    model.open(run.cases[0])
    XCTAssertTrue(model.canOpen(run.cases[0]))
    XCTAssertEqual(router.path, try [.run(XCTUnwrap(run.cases[0].ending?.runID))])
    XCTAssertFalse(model.canRunFailuresAgain, "Nothing failed")
  }

  func testOpensTheRunOfWhatFailedAgain() async throws {
    runner.outcomes = ["signing.ethSign": .failed]
    let suites = try suites()
    let model = SuiteRunViewModel(run: suites.start(.quick), suites: suites, runner: runner, router: router)
    for await isRunning in suites.$isRunning.values where !isRunning {
      break
    }
    XCTAssertTrue(model.canRunFailuresAgain)
    model.runFailuresAgain()
    XCTAssertEqual(router.path, [.suiteRun(suites.runs[0].id)])
    XCTAssertEqual(suites.runs.count, 2)
  }

  func testThePauseGetsWhatThePersonTyped() async throws {
    let suites = try suites()
    let run = suites.start(.assisted)
    let model = SuiteRunViewModel(run: run, suites: suites, runner: runner, router: router)
    var answer: SuiteRun.Answer?
    let person = CatalogEntry.Person(does: "Type it.", types: "email")
    model.typed = " me@example.com "
    model.continuePaused(.init(entry: run.cases[0].entry, person: person) { answer = $0 })
    guard case .goOn("me@example.com") = answer else { return XCTFail("\(String(describing: answer))") }
    XCTAssertEqual(model.typed, "")
    run.stop()
  }

  func testSharesTheReportAsAFile() throws {
    let suites = try suites()
    let model = SuiteRunViewModel(run: suites.start(.smoke), suites: suites, runner: runner, router: router)
    model.share(.init(showsSensitive: false, showsSDKDebug: false))
    let file = try XCTUnwrap(model.fileToShare)
    XCTAssertTrue(try String(contentsOf: file.url, encoding: .utf8).contains("Smoke"))
    XCTAssertNil(model.problem)
  }
}
