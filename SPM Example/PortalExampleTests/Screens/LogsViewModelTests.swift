//
//  LogsViewModelTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class LogsViewModelTests: XCTestCase {
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  private let visibility = LogVisibility()
  private let runner = FakeRunner()
  private let router = AppRouter()
  private lazy var store = LogStore(folder: folder, masker: Masker())
  private lazy var model = LogsViewModel(store: store, visibility: visibility, config: { .sample }, runner: runner, title: { $0.useCaseID }, router: router)

  override func setUp() async throws {
    store.write(.info, .app, "Signed in. username: ada-lovelace")
    store.write(.debug, .sdk, "request body")
    store.write(.error, .useCase, "it failed")
  }

  override func tearDown() async throws {
    // The store still writes for a moment, and it stops a debug build when its folder is gone.
    _ = await store.entries()
    try? FileManager.default.removeItem(at: folder)
  }

  private func waitForRows(_ messages: [String], line: UInt = #line) async throws {
    for _ in 0 ..< 40 where model.rows.map(\.message.hidden) != messages {
      try await Task.sleep(nanoseconds: 50_000_000)
    }
    XCTAssertEqual(model.rows.map(\.message.hidden), messages, line: line)
  }

  func testShowsTheNewestFirstAndFollowsTheFilters() async throws {
    try await waitForRows(["it failed", "Signed in. username: ••••••••"])
    visibility.choice.showsSDKDebug = true
    try await waitForRows(["it failed", "request body", "Signed in. username: ••••••••"])
    model.level = .debug
    try await waitForRows(["request body"])
    model.level = nil
    model.source = .useCase
    try await waitForRows(["it failed"])
    model.source = nil
    model.search = "SIGNED"
    try await waitForRows(["Signed in. username: ••••••••"])
  }

  func testAHiddenValueCannotBeFoundBySearching() async throws {
    try await waitForRows(["it failed", "Signed in. username: ••••••••"])
    model.search = "ada-lovelace"
    try await waitForRows([])
    visibility.choice.showsSensitive = true
    try await waitForRows(["Signed in. username: ••••••••"])
  }

  func testNewLinesAppearAndClearRemovesThem() async throws {
    try await waitForRows(["it failed", "Signed in. username: ••••••••"])
    store.write(.warn, .system, "blocked")
    try await waitForRows(["blocked", "it failed", "Signed in. username: ••••••••"])
    model.clear()
    try await waitForRows([])
  }

  func testShareSaysWhatTheFileHasInIt() async throws {
    try await waitForRows(["it failed", "Signed in. username: ••••••••"])
    model.search = "failed"
    model.share()
    let file = try XCTUnwrap(model.fileToShare)
    XCTAssertEqual(file.contents.map(\.value), ["2", "Hidden", "Left out"], "The search doesn't change the file")
    XCTAssertFalse(try String(contentsOf: file.url, encoding: .utf8).contains("ada-lovelace"))
  }

  func testSaveAllPutsTheRunsAndTheLogInOneFile() async throws {
    try await waitForRows(["it failed", "Signed in. username: ••••••••"])
    let result = MaskedText(parts: [.init(text: "share: ", isSensitive: false), .init(text: "0xsecret", isSensitive: true)])
    runner.record = .sample(.passed, json: result)
    model.saveAll()
    let file = try XCTUnwrap(model.fileToShare)
    XCTAssertEqual(file.contents.map(\.label), ["Runs", "Lines", "Sensitive data", "SDK debug lines"])
    let text = try String(contentsOf: file.url, encoding: .utf8)
    XCTAssertTrue(text.contains("it failed"))
    XCTAssertTrue(text.contains("test.case (test.case)\nPassed after 1.0 s"))
    XCTAssertTrue(text.contains("Environment: "))
    for secret in ["0xsecret", "ada-lovelace"] {
      XCTAssertFalse(text.contains(secret))
    }
    visibility.choice.showsSensitive = true
    model.saveAll()
    let all = try String(contentsOf: XCTUnwrap(model.fileToShare).url, encoding: .utf8)
    XCTAssertTrue(all.contains("0xsecret"))
    XCTAssertTrue(all.contains("Runs from before the app was opened have no sensitive values."))
  }

  func testOnlyAKnownRunCanBeOpened() {
    let record = RunRecord.sample(.passed)
    router.isShowingLogs = true
    XCTAssertFalse(model.canOpen(RunTag(id: record.id, useCaseID: "test.case")))
    runner.record = record
    XCTAssertTrue(model.canOpen(RunTag(id: record.id, useCaseID: "test.case")))
    model.open(RunTag(id: record.id, useCaseID: "test.case"))
    XCTAssertFalse(router.isShowingLogs)
    XCTAssertEqual(router.path, [.run(record.id)])
  }
}
