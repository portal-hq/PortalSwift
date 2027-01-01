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

  private func backUp(_ backups: BackupCalls, _ cipherTexts: CipherTextStoring) -> UseCase {
    BackUpWallet(id: "backup.password.backup", method: .Password, backups: backups, cipherTexts: cipherTexts)
  }

  private func recover(_ backups: BackupCalls, _ cipherTexts: CipherTextStoring) -> UseCase {
    RecoverWallet(id: "backup.password.recover", method: .Password, backups: backups, cipherTexts: cipherTexts)
  }

  func testYourServerStoresTheCipherTextBeforeTheBackupIsConfirmed() async throws {
    let calls = Calls()
    let record = try await run(
      backUp(FakeBackups(calls: calls), FakeCipherTexts(calls: calls)), inputs: password
    )
    XCTAssertEqual(record.outcome, .passed)
    XCTAssertEqual(calls.names, ["back up", "store", "complete"])
    XCTAssertEqual(record.steps.map(\.name), ["Back up the wallet", "Store the cipher text", "Confirm the backup"])
  }

  func testPortalKeepsTheCipherTextItself() async throws {
    let calls = Calls()
    let record = try await run(
      backUp(FakeBackups(calls: calls), FakeCipherTexts(calls: calls, place: .portal)), inputs: password
    )
    XCTAssertEqual(record.outcome, .passed)
    XCTAssertEqual(calls.names, ["back up", "complete"])
  }

  /// A backup that Portal doesn't list as active can't recover anything.
  func testABackupThatIsNotActiveFails() async throws {
    let calls = Calls()
    let record = try await run(
      backUp(FakeBackups(calls: calls, isActive: false), FakeCipherTexts(calls: calls)), inputs: password
    )
    XCTAssertEqual(record.outcome, .failed)
  }

  func testNothingIsBackedUpWhenThereIsNowhereToStoreIt() async throws {
    let calls = Calls()
    let record = try await run(
      backUp(FakeBackups(calls: calls), FakeCipherTexts(calls: calls, place: nil)), inputs: password
    )
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(calls.names, [])
  }

  func testRecoverBringsBackTheSameAddresses() async throws {
    let calls = Calls()
    let recover = recover(FakeBackups(calls: calls), FakeCipherTexts(calls: calls))
    let record = try await run(recover, inputs: password, in: .backedUp)
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(calls.names, ["read", "recover with cipher"])
  }

  func testAnotherAddressAfterRecoverFails() async throws {
    let calls = Calls()
    let backups = FakeBackups(calls: calls, recovered: "0x0000000000000000000000000000000000000001")
    let record = try await run(recover(backups, FakeCipherTexts(calls: calls)), inputs: password, in: .backedUp)
    XCTAssertEqual(record.outcome, .failed)
  }

  func testRecoverNeedsABackup() async throws {
    let calls = Calls()
    let recover = recover(FakeBackups(calls: calls), FakeCipherTexts(calls: calls))
    let record = try await run(recover, inputs: password)
    XCTAssertEqual(record.outcome, .notRun)
    XCTAssertEqual(record.reason?.hidden, "Needs a backup with Password")
  }

  /// The other methods show a prompt of their own.
  func testOnlyAPasswordBackupAsksForAPassword() async throws {
    let calls = Calls()
    let backUp = BackUpWallet(
      id: "backup.passkey.backup", method: .Passkey, backups: FakeBackups(calls: calls), cipherTexts: FakeCipherTexts(calls: calls)
    )
    let record = try await run(backUp)
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(calls.names, ["back up without a password", "store", "complete"])
  }

  func testASolanaWalletIsBackedUpAsItIsCreated() async throws {
    let calls = Calls()
    let add = AddSolanaAndBackUp(backups: FakeBackups(calls: calls), cipherTexts: FakeCipherTexts(calls: calls))
    let record = try await run(add, inputs: password)
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(calls.names, ["add Solana with Password", "store", "complete"])
  }

  func testEveryMethodOfTheCatalogIsKnown() async throws {
    let entry = try XCTUnwrap(ExampleSpec(bundle: .main).catalog.entry("backup.solanaAndBackup"))
    let methods = try XCTUnwrap(entry.inputs.first { $0.name == "method" }?.choices)
    for method in methods {
      let calls = Calls()
      let add = AddSolanaAndBackUp(backups: FakeBackups(calls: calls), cipherTexts: FakeCipherTexts(calls: calls))
      let record = try await run(add, inputs: password.merging(["method": method]) { $1 })
      XCTAssertEqual(record.outcome, .passed, "\(method): \(record.reason?.hidden ?? "")")
    }
  }

  func testFirebaseSaysWhoIsSignedIn() async throws {
    let account = FakeFirebase()
    let signUp = try await run(FirebaseSignIn(id: "backup.firebase.signUp", action: .signUp, account: account), inputs: password)
    XCTAssertEqual(signUp.outcome, .passed, signUp.reason?.hidden ?? "")
    let signOut = try await run(FirebaseSignIn(id: "backup.firebase.signOut", action: .signOut, account: account))
    XCTAssertEqual(signOut.outcome, .passed, signOut.reason?.hidden ?? "")
    let signIn = try await run(FirebaseSignIn(id: "backup.firebase.signIn", action: .signIn, account: account), inputs: password)
    XCTAssertEqual(signIn.outcome, .passed, signIn.reason?.hidden ?? "")
    XCTAssertEqual(account.calls, ["sign up example@example.com", "sign out", "sign in example@example.com"])
  }

  func testFirebaseCasesNeedItsFile() async throws {
    var state = AppState.ready
    state.isFirebaseSetUp = false
    let record = try await run(
      FirebaseSignIn(id: "backup.firebase.signUp", action: .signUp, account: FakeFirebase()), inputs: password, in: state
    )
    XCTAssertEqual(record.outcome, .notRun)
    XCTAssertEqual(record.reason?.hidden, "Firebase isn't set up")
  }
}

private final class FakeFirebase: FirebaseSigningIn, @unchecked Sendable {
  var email: String?
  private(set) var calls: [String] = []

  func signUp(email: String, password _: String) async throws {
    calls.append("sign up \(email)")
    self.email = email
  }

  func signIn(email: String, password _: String) async throws {
    calls.append("sign in \(email)")
    self.email = email
  }

  func signOut() async throws {
    calls.append("sign out")
    email = nil
  }
}
