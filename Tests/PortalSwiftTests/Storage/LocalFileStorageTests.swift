//
//  LocalFileStorageTests.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

@testable import PortalSwift
import XCTest

final class LocalFileStorageTests: XCTestCase {
  private var fileName = ""
  private var storage: LocalFileStorage!

  private let keyA = String(repeating: "a", count: 64)
  private let keyB = String(repeating: "b", count: 64)

  override func setUpWithError() throws {
    fileName = "PORTAL_BACKUP_SHARE_TEST_\(UUID().uuidString)"
    storage = LocalFileStorage(fileName: fileName)
    // An app always has a documents directory; a fresh test simulator may not have created it yet.
    let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    for file in files where file.hasPrefix(fileName) {
      try? FileManager.default.removeItem(at: directory.appendingPathComponent(file))
    }
    storage = nil
  }

  private func url(_ name: String) -> URL {
    FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
  }

  private func contents(_ name: String) -> String? {
    try? String(contentsOf: url(name))
  }

  private func store(_ value: String, in name: String) throws {
    try value.write(to: url(name), atomically: true, encoding: .utf8)
  }
}

// MARK: - labelled backup key tests

extension LocalFileStorageTests {
  func test_writeWithPairIds_willStoreOneFilePerPair_withoutTouchingTheOriginalFile() async throws {
    // given
    try store(keyA, in: fileName)

    // and given
    let success = try await storage.write(keyB, backupSharePairIds: ["pair-ed", "pair-secp"])

    // then
    XCTAssertTrue(success)
    XCTAssertEqual(contents("\(fileName).pair-ed"), keyB)
    XCTAssertEqual(contents("\(fileName).pair-secp"), keyB)
    XCTAssertEqual(contents(fileName), keyA)
  }

  func test_writeWithPairIds_willRejectAPairIdThatIsNotAPlainIdentifier() async throws {
    do {
      // given
      _ = try await storage.write(keyB, backupSharePairIds: ["../escape"])
      XCTFail("Expected error not thrown for a pair id with path characters.")
    } catch {
      // then
      guard case .writeError = error as? LocalFileStorageError else {
        return XCTFail("Unexpected error: \(error)")
      }
    }
  }

  func test_writeWithoutPairIds_willThrow_withoutTouchingTheOriginalFile() async throws {
    // given
    try store(keyA, in: fileName)

    do {
      // and given
      _ = try await storage.write(keyB, backupSharePairIds: [])
      XCTFail("Expected error not thrown for a labelled write without pair ids.")
    } catch {
      // then
      guard case .writeError = error as? LocalFileStorageError else {
        return XCTFail("Unexpected error: \(error)")
      }
      XCTAssertEqual(contents(fileName), keyA)
    }
  }

  func test_readFirstMatchingKey_willTryTheActivePairFileFirst_thenTheOriginalFile() async throws {
    // given
    try store(keyA, in: "\(fileName).active")
    try store(keyB, in: fileName)
    var tried: [String] = []

    // and given
    let key = try await storage.readFirstMatchingKey(backupSharePairIds: ["active"]) { candidate in
      tried.append(candidate)
      return candidate == self.keyB
    }

    // then
    XCTAssertEqual(key, keyB)
    XCTAssertEqual(tried, [keyA, keyB])
  }

  func test_readFirstMatchingKey_willIgnoreAPendingBackupsFile() async throws {
    // given an interrupted re-backup left its key under its own pair id
    try store(keyA, in: "\(fileName).pending")
    try store(keyB, in: fileName)
    var tried: [String] = []

    // and given
    let key = try await storage.readFirstMatchingKey(backupSharePairIds: ["active"]) { candidate in
      tried.append(candidate)
      return true
    }

    // then
    XCTAssertEqual(key, keyB)
    XCTAssertEqual(tried, [keyB])
  }

  func test_readFirstMatchingKey_willReturnNil_whenNoKeyIsAccepted() async throws {
    // given
    try store(keyB, in: fileName)

    // and given
    let key = try await storage.readFirstMatchingKey(backupSharePairIds: []) { _ in false }

    // then
    XCTAssertNil(key)
  }

  func test_readFirstMatchingKey_willThrowReadError_whenNoKeyIsStored() async throws {
    do {
      // given
      _ = try await storage.readFirstMatchingKey(backupSharePairIds: ["active"]) { _ in true }
      XCTFail("Expected error not thrown when no key file exists.")
    } catch {
      // then
      guard case .readError = error as? LocalFileStorageError else {
        return XCTFail("Unexpected error: \(error)")
      }
    }
  }

  func test_promoteBackupKey_willCopyTheNewKeyToTheOriginalFile() async throws {
    // given
    try store(keyB, in: "\(fileName).new-ed")
    try store(keyB, in: "\(fileName).new-secp")
    try store(keyA, in: fileName)

    // and given
    try await storage.promoteBackupKey(backupSharePairIds: ["new-ed", "new-secp"])

    // then
    XCTAssertEqual(contents(fileName), keyB)
  }

  func test_promoteBackupKey_willThrow_andLeaveTheOriginalFile_whenAPairFileIsMissing() async throws {
    // given
    try store(keyB, in: "\(fileName).new-ed")
    try store(keyA, in: fileName)

    do {
      // and given
      try await storage.promoteBackupKey(backupSharePairIds: ["new-ed", "new-secp"])
      XCTFail("Expected error not thrown when a pair file is missing.")
    } catch {
      // then
      XCTAssertEqual(contents(fileName), keyA)
    }
  }

  func test_deleteBackupKeys_willDeleteOnlyThePairFiles() async throws {
    // given
    try store(keyA, in: "\(fileName).old")
    try store(keyB, in: "\(fileName).new")
    try store(keyA, in: fileName)

    // and given
    try await storage.deleteBackupKeys(backupSharePairIds: ["old"])

    // then
    XCTAssertNil(contents("\(fileName).old"))
    XCTAssertEqual(contents("\(fileName).new"), keyB)
    XCTAssertEqual(contents(fileName), keyA)
  }
}
