//
//  BackupTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

@MainActor
final class BackupTests: XCTestCase {
  private let password = ["password": "correct horse"]

  func testYourServerStoresTheCipherTextBeforeTheBackupIsConfirmed() async throws {
    let calls = Calls()
    let record = try await run(
      PasswordBackup(backups: FakeBackups(calls: calls), cipherTexts: FakeCipherTexts(calls: calls)), inputs: password
    )
    XCTAssertEqual(record.outcome, .passed)
    XCTAssertEqual(calls.names, ["back up", "store", "complete"])
    XCTAssertEqual(record.steps.map(\.name), ["Back up the wallet", "Store the cipher text", "Confirm the backup"])
  }

  func testPortalKeepsTheCipherTextItself() async throws {
    let calls = Calls()
    let record = try await run(
      PasswordBackup(backups: FakeBackups(calls: calls), cipherTexts: FakeCipherTexts(calls: calls, place: .portal)), inputs: password
    )
    XCTAssertEqual(record.outcome, .passed)
    XCTAssertEqual(calls.names, ["back up", "complete"])
  }

  /// A backup that Portal doesn't list as active can't recover anything.
  func testABackupThatIsNotActiveFails() async throws {
    let calls = Calls()
    let record = try await run(
      PasswordBackup(backups: FakeBackups(calls: calls, isActive: false), cipherTexts: FakeCipherTexts(calls: calls)), inputs: password
    )
    XCTAssertEqual(record.outcome, .failed)
  }

  func testNothingIsBackedUpWhenThereIsNowhereToStoreIt() async throws {
    let calls = Calls()
    let record = try await run(
      PasswordBackup(backups: FakeBackups(calls: calls), cipherTexts: FakeCipherTexts(calls: calls, place: nil)), inputs: password
    )
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(calls.names, [])
  }

  func testRecoverBringsBackTheSameAddresses() async throws {
    let calls = Calls()
    let recover = PasswordRecover(backups: FakeBackups(calls: calls), cipherTexts: FakeCipherTexts(calls: calls))
    let record = try await run(recover, inputs: password, in: .backedUp)
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(calls.names, ["read", "recover with cipher"])
  }

  func testAnotherAddressAfterRecoverFails() async throws {
    let calls = Calls()
    let backups = FakeBackups(calls: calls, recovered: "0x0000000000000000000000000000000000000001")
    let record = try await run(PasswordRecover(backups: backups, cipherTexts: FakeCipherTexts(calls: calls)), inputs: password, in: .backedUp)
    XCTAssertEqual(record.outcome, .failed)
  }

  func testRecoverNeedsABackup() async throws {
    let calls = Calls()
    let recover = PasswordRecover(backups: FakeBackups(calls: calls), cipherTexts: FakeCipherTexts(calls: calls))
    let record = try await run(recover, inputs: password)
    XCTAssertEqual(record.outcome, .notRun)
    XCTAssertEqual(record.reason?.hidden, "Needs a password backup")
  }
}

/// The order in which a use case called its fakes.
private final class Calls: @unchecked Sendable {
  var names: [String] = []
}

private struct FakeBackups: BackupCalls {
  static let address = "0x9c2f6a1b3e5d7c8f0a2b4c6d8e0f1a3b5c7d41be"

  let calls: Calls
  var isActive = true
  var recovered = address

  func backUp(password _: String) async throws -> PortalBackupWalletResult {
    calls.names.append("back up")
    return PortalBackupWalletResult(cipherText: "cipher", backupSharePairIds: ["pair"], storageCallback: {})
  }

  func complete(_: PortalBackupWalletResult) async throws -> Bool {
    calls.names.append("complete")
    return isActive
  }

  func recover(password _: String, cipherText: String?) async throws -> RecoveredWallet {
    calls.names.append("recover with \(cipherText ?? "nothing")")
    return RecoveredWallet(ethereum: recovered, solana: "sol", onDevice: true)
  }

  func client() async throws -> ClientResponse { try .sample(ethereum: Self.address, solana: "sol") }
}

private struct FakeCipherTexts: CipherTextStoring {
  let calls: Calls
  /// `nil` when there is nowhere to keep it.
  var place: BackupShareStorage? = .custodian(exchangeUserId: "42")

  func place(for _: ClientResponse) async throws -> BackupShareStorage {
    guard let place else { throw NoBackupShareStorageError() }
    return place
  }

  func store(_: PortalBackupWalletResult, of _: BackupMethods) async throws { calls.names.append("store") }

  func cipherText(of _: BackupMethods, for _: ClientResponse) async throws -> String? {
    calls.names.append("read")
    return "cipher"
  }
}
