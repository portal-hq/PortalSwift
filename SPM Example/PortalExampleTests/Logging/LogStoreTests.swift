//
//  LogStoreTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
@testable import PortalSwift
import XCTest

final class LogStoreTests: XCTestCase {
  private let masker = Masker()
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

  override func tearDown() {
    try? FileManager.default.removeItem(at: folder)
  }

  private func store(limit: Int = 5000) -> LogStore { LogStore(folder: folder, masker: masker, limit: limit) }

  private func file(_ name: String) throws -> String {
    try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
  }

  func testLinesSurviveARestart() async {
    let first = store()
    let run = RunTag(id: UUID(), useCaseID: "signing.personalSign")
    first.follow(run)
    first.write(.info, .sdk, "password=hunter2-long done")
    first.follow(nil)
    first.write(.error, .app, "second")
    let written = await first.entries()

    let second = store()
    second.write(.info, .app, "third")
    let loaded = await second.entries()
    XCTAssertEqual(loaded.map(\.message.hidden), ["password=•••••••• done", "second", "third"])
    XCTAssertEqual(loaded.first?.message, written.first?.message, "The hidden value is back")
    XCTAssertEqual(loaded.first?.run, run)
    XCTAssertNil(loaded.last?.run)
    XCTAssertEqual(loaded.map(\.id), [1, 2, 3])
    let ofRun = await second.entries(ofRun: run.id)
    XCTAssertEqual(ofRun.map(\.id), [1])
  }

  func testTheMainFileHasNoSecrets() async throws {
    let store = store()
    store.write(.debug, .sdk, #"{"clientApiKey":"key-1234567"}"#)
    _ = await store.entries()
    XCTAssertFalse(try file("log.jsonl").contains("key-1234567"))
    XCTAssertTrue(try file("log-values.jsonl").contains("key-1234567"))
  }

  /// The SDK can log a value before the app learns that it is secret.
  func testASecretLearnedLaterIsHiddenInOldLines() async throws {
    let store = store()
    store.write(.debug, .sdk, "result abcdef123456 returned")
    _ = await store.entries()
    XCTAssertTrue(try file("log.jsonl").contains("abcdef123456"))

    masker.add(secret: "abcdef123456")
    let entries = await store.entries()
    XCTAssertEqual(entries.first?.message.hidden, "result •••••••• returned")
    XCTAssertFalse(try file("log.jsonl").contains("abcdef123456"))
  }

  func testOldLinesGoWhenThereAreTooMany() async throws {
    let store = store(limit: 10)
    for number in 1 ... 25 {
      store.write(.info, .app, "line \(number)")
    }
    let entries = await store.entries()
    XCTAssertLessThanOrEqual(entries.count, 11)
    XCTAssertEqual(entries.last?.message.hidden, "line 25")
    XCTAssertEqual(try file("log.jsonl").split(separator: "\n").count, entries.count)
  }

  func testClearRemovesTheFiles() async {
    let store = store()
    store.write(.info, .app, "password=hunter2-long")
    store.clear()
    let entries = await store.entries()
    XCTAssertTrue(entries.isEmpty)
    XCTAssertEqual(try? FileManager.default.contentsOfDirectory(atPath: folder.path), [])
  }

  func testALineThatWasCutOffIsSkippedAndTheNextOneIsKept() async throws {
    let store = store()
    store.write(.info, .app, "whole")
    _ = await store.entries()
    let log = folder.appendingPathComponent("log.jsonl")
    try Data((file("log.jsonl") + #"{"id":2,"da"#).utf8).write(to: log)
    let afterRestart = self.store()
    afterRestart.write(.info, .app, "next")
    _ = await afterRestart.entries()
    let entries = await self.store().entries()
    XCTAssertEqual(entries.map(\.message.hidden), ["whole", "next"])
  }

  /// This replaces the handler of the app that hosts the tests. No other test needs that one.
  func testTheSDKsLinesArriveUpToTheChosenLevel() async {
    let store = store()
    SDKLogs.send(to: store, upTo: .info)
    PortalLogger.shared.debug("too detailed")
    PortalLogger.shared.info("signing started")
    PortalLogger.shared.error("it broke")
    SDKLogs.send(to: store, upTo: .none)
    PortalLogger.shared.error("not wanted any more")

    let entries = await store.entries()
    XCTAssertEqual(entries.map(\.message.hidden), ["signing started", "it broke"])
    XCTAssertEqual(entries.map(\.level), [.info, .error])
    XCTAssertEqual(entries.map(\.source), [.sdk, .sdk])
  }
}
