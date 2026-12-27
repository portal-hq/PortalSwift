//
//  UseCaseRunnerTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

@MainActor
final class UseCaseRunnerTests: XCTestCase {
  private let masker = Masker()
  private let log = FakeLog()

  private func runner(state: AppState = .ready, _ work: @escaping (RunContext) async throws -> UseCaseOutput) -> UseCaseRunner {
    UseCaseRunner(useCases: [FakeUseCase(work: work)], masker: masker, log: log, appState: { state }, config: { .sample })
  }

  /// Starts a run and waits for it to end.
  private func record(_ runner: UseCaseRunner, _ entry: CatalogEntry, inputs: [String: String] = [:]) async throws -> RunRecord {
    try await end(of: runner.start(entry, inputs: inputs))
  }

  private func end(of progress: RunProgress) async throws -> RunRecord {
    for await record in progress.$record.values {
      if let record { return record }
    }
    throw CancellationError()
  }

  func testPassesWhenTheWorkSucceedsAndTheChecksHold() async throws {
    let entry = try CatalogEntry.sample(highlights: ["hash"], checks: #"[{ "type": "notEmpty", "path": "hash" }]"#)
    let record = try await record(runner { _ in UseCaseOutput(["hash": "0x1"]) }, entry)
    XCTAssertEqual(record.outcome, .passed)
    XCTAssertEqual(record.summary, [.init(label: "Hash", value: masker.mask("0x1"))])
    XCTAssertNil(record.reason)
  }

  func testFailsWhenACheckDoesNotHold() async throws {
    let entry = try CatalogEntry.sample(checks: #"[{ "type": "notEmpty", "path": "hash" }]"#)
    let record = try await record(runner { _ in UseCaseOutput(["hash": ""]) }, entry)
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.reason?.hidden, "Check failed: Hash is not empty. It is empty")
  }

  func testFailsOnAMistakeInTheCatalog() async throws {
    let entry = try CatalogEntry.sample(checks: #"[{ "type": "isNice", "path": "hash" }]"#)
    let record = try await record(runner { _ in UseCaseOutput(["hash": "0x1"]) }, entry)
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.reason?.hidden, "Invalid check: unknown type isNice")
  }

  func testFailsWithTheSDKsError() async throws {
    let record = try await record(runner { _ in throw PortalRequestsError.unauthorized }, .sample())
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.error?.type, "PortalRequestsError.unauthorized")
  }

  func testIsBlockedWhenTheNetworkOrARateLimitIsInTheWay() async throws {
    for error in [URLError(.notConnectedToInternet), PortalRequestsError.clientError("429 - slow down", url: "")] as [Error] {
      let record = try await record(runner { _ in throw error }, .sample())
      XCTAssertEqual(record.outcome, .blocked, "\(error)")
    }
  }

  func testAServerErrorIsAFailure() async throws {
    let record = try await record(runner { _ in throw PortalRequestsError.internalServerError("500 - no", url: "") }, .sample())
    XCTAssertEqual(record.outcome, .failed)
  }

  func testTimesOutEvenWhenTheWorkCannotBeCancelled() async throws {
    let runner = runner { _ in
      await withCheckedContinuation { done in
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { done.resume() }
      }
      return UseCaseOutput("late")
    }
    let entry = try CatalogEntry.sample(timeoutSeconds: 0.2)
    let first = try await record(runner, entry)
    XCTAssertEqual(first.outcome, .failed)
    XCTAssertEqual(first.error?.type, "Exceeded")

    // The first run's work is still going, so the second one waits for it and then runs out of time.
    let second = try await record(runner, entry)
    XCTAssertEqual(second.outcome, .failed)
    XCTAssertLessThan(second.duration, 0.5)
  }

  func testALockedUseCaseIsNotRun() async throws {
    var didRun = false
    let runner = runner(state: AppState()) { _ in didRun = true; return UseCaseOutput("") }
    let record = try await record(runner, .sample(requires: ["signedIn"]))
    XCTAssertEqual(record.outcome, .notRun)
    XCTAssertEqual(record.reason?.hidden, "Needs sign in")
    XCTAssertFalse(didRun)
  }

  func testOnlyOneUseCaseRunsAtATime() async throws {
    let runner = runner { _ in
      try await Task.sleep(nanoseconds: 200_000_000)
      return UseCaseOutput("")
    }
    let first = try runner.start(.sample(), inputs: [:])
    let second = try await record(runner, .sample())
    XCTAssertEqual(second.outcome, .notRun)
    XCTAssertNil(log.lines.last { $0.message.hidden.contains("not run") }?.run, "It isn't part of the run that is going on")
    XCTAssertEqual(second.reason?.hidden, "Another use case is running")
    XCTAssertTrue(runner.activeRun(of: "test.case") === first)
    let firstRecord = try await end(of: first)
    XCTAssertEqual(firstRecord.outcome, .passed)
    XCTAssertNil(runner.activeRun(of: "test.case"))
  }

  func testStopLetsTheStepFinishAndSkipsTheRest() async throws {
    var ranSecond = false
    let runner = runner { run in
      try await run.step("First") { try await Task.sleep(nanoseconds: 200_000_000) }
      try await run.step("Second") { ranSecond = true }
      return UseCaseOutput("")
    }
    let progress = try runner.start(.sample(shape: "flow"), inputs: [:])
    progress.stopAfterThisStep()
    // Asked to stop before the first step began, so nothing runs.
    let record = try await end(of: progress)
    XCTAssertEqual(record.outcome, .stopped)
    XCTAssertFalse(ranSecond)
  }

  func testAFailedStepIsMarked() async throws {
    let runner = runner { run in
      try await run.step("First") {}
      try await run.step("Second") { throw URLError(.badURL) }
      return UseCaseOutput("")
    }
    let record = try await record(runner, .sample(shape: "flow"))
    XCTAssertEqual(record.steps.map(\.outcome), [.passed, .failed])
  }

  /// The errors arrive as `Error`, which hides their type unless it is asked for in the right way.
  func testNamesEveryKindOfError() {
    let system: Error = NSError(domain: "io.test", code: 7, userInfo: [NSLocalizedDescriptionKey: "It broke"])
    XCTAssertEqual(system.displayType, "io.test 7")
    XCTAssertEqual(system.displayMessage, "It broke")
    let offline: Error = URLError(.notConnectedToInternet)
    XCTAssertEqual(offline.displayType, "NSURLErrorDomain -1009")
    let sdk: Error = PortalRequestsError.unauthorized
    XCTAssertEqual(sdk.displayType, "PortalRequestsError.unauthorized")
    let app: Error = DemoBackendError.refused
    XCTAssertEqual(app.displayType, "DemoBackendError.refused")
    XCTAssertEqual(app.displayMessage, DemoBackendError.refused.errorDescription)
  }

  func testARunCanBeFollowedInTheLog() async throws {
    let runner = runner { [log] run in
      try await run.step("First") { log.write(.debug, .sdk, "from the SDK") }
      log.write(.warn, .system, "The main thread was blocked for 0.8 s")
      throw PortalRequestsError.unauthorized
    }
    let entry = try CatalogEntry.sample(inputs: #"[{ "name": "to", "title": "To", "type": "text" }]"#)
    let record = try await record(runner, entry, inputs: ["to": "0x1"])

    XCTAssertEqual(log.texts.first, "test.case started")
    XCTAssertTrue(log.texts.contains("Input to: 0x1"))
    XCTAssertTrue(log.texts.contains("Step started: First"))
    XCTAssertTrue(log.texts.last?.hasPrefix("test.case failed after 0.0 s. PortalRequestsError.unauthorized: ") == true, log.texts.last ?? "")
    XCTAssertEqual(log.lines.last?.level, .error)
    XCTAssertEqual(record.warnings, ["The main thread was blocked for 0.8 s"])
    XCTAssertTrue(log.lines.allSatisfy { $0.run == RunTag(id: record.id, useCaseID: "test.case") }, "Every line belongs to the run")

    log.write(.info, .app, "after the run")
    XCTAssertNil(log.lines.last?.run)
  }

  /// A key the SDK returns is secret everywhere from then on, whatever the field is called there.
  func testASecretResultIsHiddenEverywhere() async throws {
    let entry = try CatalogEntry.sample(checks: #"[{ "type": "equals", "path": "copy", "value": "x" }]"#)
    let record = try await record(runner { _ in UseCaseOutput(["privateKey": "abcdef123456", "copy": "abcdef123456"]) }, entry)
    XCTAssertEqual(record.checks.first?.detail, "Got ••••••••")
    XCTAssertEqual(record.reason?.hidden, "Check failed: Copy is x. Got ••••••••")
    XCTAssertEqual(record.json?.text(showingSensitive: true).contains("abcdef123456"), true)
  }

  func testARecordHidesSecrets() async throws {
    let entry = try CatalogEntry.sample(
      inputs: #"[{ "name": "password", "title": "Password", "type": "secret" }, { "name": "to", "title": "To", "type": "text" }]"#,
      highlights: ["privateKey", "note"]
    )
    let output = ["privateKey": "abcdef123456", "note": "used my-password-1"]
    let record = try await record(runner { _ in UseCaseOutput(output) }, entry, inputs: ["password": "my-password-1", "to": "0x1"])
    let saved = try String(decoding: JSONEncoder().encode(record), as: UTF8.self)
    XCTAssertFalse(saved.contains("my-password-1"))
    XCTAssertFalse(saved.contains("abcdef123456"))
    XCTAssertEqual(record.inputs, ["to": "0x1"])
  }

  func testLabelsReadLikeWords() {
    XCTAssertEqual("transactionHash".asLabel, "Transaction hash")
    XCTAssertEqual("chainId".asLabel, "Chain ID")
    XCTAssertEqual("data.explorerUrl".asLabel, "Explorer URL")
    XCTAssertEqual("backupSharePairIds".asLabel, "Backup share pair IDs")
  }
}
