//
//  RunDetailTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class RunDetailTests: XCTestCase {
  private let masker = Masker()

  /// Runs a use case that logs, takes a step and returns a password.
  private func record() async throws -> (record: RunRecord, entry: CatalogEntry, log: FakeLog, runner: UseCaseRunner) {
    let entry = try CatalogEntry.sample(
      inputs: #"[{ "name": "network", "title": "Network", "type": "network", "default": "eip155:10143" }]"#, highlights: ["password"]
    )
    let log = FakeLog()
    let useCase = FakeUseCase { run in
      try await run.step("Ask") {}
      return UseCaseOutput(["password": "hunter2-long"])
    }
    let runner = UseCaseRunner(useCases: [useCase], masker: masker, log: log, appState: { .ready }, config: { .sample })
    for await record in runner.start(entry, inputs: ["network": "eip155:10143"]).$record.values {
      if let record { return (record, entry, log, runner) }
    }
    throw CancellationError()
  }

  func testShowsWhatWentInAndOpensItAgain() async throws {
    let run = try await record()
    XCTAssertEqual(run.runner.record(run.record.id)?.id, run.record.id)
    let router = AppRouter()
    let model = RunDetailViewModel(record: run.record, entry: run.entry, networks: [.monad], router: router, log: run.log)
    XCTAssertEqual(model.inputs.map(\.value), ["Monad testnet"])
    await model.load()
    XCTAssertFalse(model.log.isEmpty)
    model.runAgain()
    XCTAssertEqual(router.path, [.rerun(run.record.id)])
  }

  func testASharedRunFollowsTheSwitches() async throws {
    let run = try await record()
    func text(sensitive: Bool) -> String {
      RunExport(title: "Test", record: run.record, log: run.log.lines, visibility: .init(showsSensitive: sensitive)).text
    }
    let safe = text(sensitive: false)
    for part in ["Test (test.case)\nPassed after", "User: ••••••••", "network: eip155:10143", "Passed: Ask", "\"password\": \"••••••••\"", "Log\n"] {
      XCTAssertTrue(safe.contains(part), part)
    }
    XCTAssertFalse(safe.contains("hunter2-long") || safe.contains("ada-lovelace"))
    XCTAssertTrue(text(sensitive: true).contains("hunter2-long"))
    XCTAssertTrue(text(sensitive: true).contains("ada-lovelace"))
  }
}
