//
//  PortalLogHandlerTests.swift
//  PortalSwiftTests
//
//  Created by Ahmed Ragab
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

import Foundation
@testable import PortalSwift
import XCTest

/// `Portal.setLogHandler(level:_:)`: which lines reach the host app's handler, and what does and
/// does not change that.
final class PortalLogHandlerTests: XCTestCase {
  private var received = ReceivedEntries()

  override func setUpWithError() throws {
    try super.setUpWithError()
    self.received = ReceivedEntries()
    PortalLogger.shared.setLogLevel(.none)
  }

  override func tearDownWithError() throws {
    Portal.setLogHandler(level: .none, nil)
    PortalLogger.shared.setLogLevel(.none)
    try super.tearDownWithError()
  }

  func test_handler_willReceiveLinesUpToItsLevel() {
    self.installHandler(level: .warn)

    self.logOneLineAtEachLevel()

    XCTAssertEqual(self.received.levels, [.warn, .error])
    XCTAssertEqual(self.received.messages, ["w", "e"])
  }

  func test_handler_willReceiveEveryLine_atDebug() {
    self.installHandler(level: .debug)

    self.logOneLineAtEachLevel()

    XCTAssertEqual(self.received.levels, [.debug, .info, .warn, .error])
  }

  func test_handler_willReceiveNothing_atNone() {
    self.installHandler(level: .none)

    self.logOneLineAtEachLevel()

    XCTAssertEqual(self.received.messages, [])
  }

  func test_entry_willCarryTheTimeAndCategory() throws {
    self.installHandler(level: .info)
    let before = Date()

    PortalLogger.shared.info("i")

    let entry = try XCTUnwrap(self.received.entries.first)
    XCTAssertEqual(entry.category, "General")
    XCTAssertGreaterThanOrEqual(entry.date, before)
    XCTAssertLessThanOrEqual(entry.date, Date())
  }

  func test_handler_willReceiveNothing_afterRemoval() {
    self.installHandler(level: .debug)
    Portal.setLogHandler(level: .debug, nil)

    self.logOneLineAtEachLevel()

    XCTAssertEqual(self.received.messages, [])
  }

  func test_settingAnotherHandler_willReplaceTheFirst() {
    let second = ReceivedEntries()
    self.installHandler(level: .debug)
    Portal.setLogHandler(level: .debug) { second.append($0) }

    PortalLogger.shared.info("i")

    XCTAssertEqual(self.received.messages, [])
    XCTAssertEqual(second.messages, ["i"])
  }

  func test_setLogLevel_willNotChangeWhatTheHandlerReceives() {
    self.installHandler(level: .info)

    PortalLogger.shared.setLogLevel(.none)
    PortalLogger.shared.info("while the system log is off")
    PortalLogger.shared.setLogLevel(.debug)
    PortalLogger.shared.debug("more detailed than the handler asked for")

    XCTAssertEqual(self.received.messages, ["while the system log is off"])
  }

  func test_creatingAPortal_willNotSilenceTheHandler() throws {
    self.installHandler(level: .info)

    let portal = try self.makePortal()
    PortalLogger.shared.info("after init")

    XCTAssertEqual(PortalLogger.shared.logLevel, .none, "Precondition: init resets the system log level")
    XCTAssertTrue(self.received.messages.contains("after init"))
    withExtendedLifetime(portal) {}
  }

  func test_handler_willReceiveClientAuthLines_beforeAnyPortalExists() async throws {
    let requests = RecordingPortalRequests()
    requests.enqueue(AuthTestFixtures.sentResponse)
    let auth = AuthTestFixtures.makeAuth(requests: requests)
    self.installHandler(level: .debug)

    try await auth.sendMagicLink("user@example.com")

    XCTAssertTrue(self.received.messages.contains { $0.contains("PortalAuth.sendMagicLink()") })
  }

  func test_handler_mayReplaceItself_withoutDeadlocking() {
    let received = self.received
    Portal.setLogHandler(level: .debug) { entry in
      received.append(entry)
      Portal.setLogHandler(level: .none, nil)
    }

    PortalLogger.shared.info("first")
    PortalLogger.shared.info("second")

    XCTAssertEqual(received.messages, ["first"])
  }

  // MARK: - Helpers

  private func installHandler(level: PortalLogLevel) {
    let received = self.received
    Portal.setLogHandler(level: level) { received.append($0) }
  }

  private func logOneLineAtEachLevel() {
    PortalLogger.shared.debug("d")
    PortalLogger.shared.info("i")
    PortalLogger.shared.warn("w")
    PortalLogger.shared.error("e")
  }

  private func makePortal() throws -> Portal {
    try Portal(
      MockConstants.mockApiKey,
      withRpcConfig: ["eip155:11155111": "https://\(MockConstants.mockHost)/test-rpc"],
      apiHost: MockConstants.mockHost,
      api: PortalApi(
        credentials: StaticCredentials(MockConstants.mockApiKey),
        apiHost: MockConstants.mockHost,
        requests: MockPortalRequests()
      ),
      binary: MockMobileWrapper(),
      gDrive: MockGDriveStorage(),
      iCloud: MockICloudStorage(),
      keychain: MockPortalKeychain(),
      mpc: MockPortalMpc(),
      passwords: MockPasswordStorage()
    )
  }
}

/// Collects entries from whichever thread the SDK logs on.
private final class ReceivedEntries: @unchecked Sendable {
  private let lock = NSLock()
  private var _entries: [PortalLogEntry] = []

  var entries: [PortalLogEntry] {
    self.lock.lock()
    defer { self.lock.unlock() }
    return self._entries
  }

  var messages: [String] {
    self.entries.map { $0.message }
  }

  var levels: [PortalLogLevel] {
    self.entries.map { $0.level }
  }

  func append(_ entry: PortalLogEntry) {
    self.lock.lock()
    defer { self.lock.unlock() }
    self._entries.append(entry)
  }
}
