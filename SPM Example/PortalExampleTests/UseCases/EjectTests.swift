//
//  EjectTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

@MainActor
final class EjectTests: XCTestCase {
  private let password = ["password": "correct horse"]
  private let calls = Calls()

  private func eject(
    _ id: String, _ scope: EjectKeys.Scope, keys: FakeEjects? = nil, signing: FakeSigning = FakeSigning(),
    solana: String = "FVen3X669xLzsi6N2V91DoiyzHzg1uAgqiT8jZ9nS96Z"
  ) -> UseCase {
    EjectKeys(
      id: id, method: .Password, scope: scope, backups: FakeBackups(calls: calls, solana: solana), ejects: keys ?? FakeEjects(calls: calls),
      server: FakePermission(calls: calls), signing: signing
    )
  }

  func testYourServerAllowsItBeforeTheKeysAreEjected() async throws {
    let record = try await run(eject("eject.password.ethereum", .ethereum), inputs: password, in: .ejectable)
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(calls.names, ["allow 1", "eject Ethereum with cipher"])
  }

  func testEjectAllAlsoProvesTheSolanaKey() async throws {
    let own = try await run(eject("eject.password.all", .all), inputs: password, in: .ejectable)
    XCTAssertEqual(own.outcome, .passed, own.reason?.hidden ?? "")
    XCTAssertEqual(calls.names, ["allow 2", "eject all with cipher"])

    let ofAnotherWallet = eject("eject.password.all", .all, solana: "7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU")
    let other = try await run(ofAnotherWallet, inputs: password, in: .ejectable)
    XCTAssertEqual(other.outcome, .failed)
    XCTAssertEqual(other.checks.filter { !$0.passed }.count, 1)
  }

  func testAKeyOfAnotherWalletFails() async throws {
    var signing = FakeSigning()
    signing.signer = "0x0000000000000000000000000000000000000001"
    let record = try await run(eject("eject.password.ethereum", .ethereum, signing: signing), inputs: password, in: .ejectable)
    XCTAssertEqual(record.outcome, .failed)
  }

  /// The error of a malformed key must not repeat it.
  func testTheErrorOfAWrongKeyDoesNotShowIt() async throws {
    let keys = FakeEjects(calls: calls, ethereum: "not-a-key")
    let record = try await run(eject("eject.password.ethereum", .ethereum, keys: keys), inputs: password, in: .ejectable)
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertFalse(record.reason?.text(showingSensitive: true).contains("not-a-key") ?? true)
  }

  func testTheKeyIsHiddenInTheResult() async throws {
    let record = try await run(eject("eject.password.ethereum", .ethereum), inputs: password, in: .ejectable)
    let json = try XCTUnwrap(record.json)
    XCTAssertFalse(json.hidden.contains(FakeEjects.keyOne))
    XCTAssertTrue(json.text(showingSensitive: true).contains(FakeEjects.keyOne))
  }

  // MARK: - The public key of a key

  func testTheKeysOfTheStandardsGiveTheirPublicKeys() throws {
    XCTAssertEqual(
      try PublicKey.ofEthereum(FakeEjects.keyOne),
      "79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8"
    )
    XCTAssertEqual(
      try PublicKey.ofEthereum("0x" + String(repeating: "0", count: 63) + "2"),
      "c6047f9441ed7d6d3045406e95c07cd85c778e4b8cef3ca7abac09b95c709ee51ae168fea63dc339a3c58419466ceaeef7f632653266d0e1236431a950cfe52a"
    )
    // The first two keys of RFC 8032, as numbers.
    XCTAssertEqual(try PublicKey.ofSolana("4GGh2VrEgkH7MVktXDJ9Wcqr6X9rdybhFQuQxYmjs67G"), "FVen3X669xLzsi6N2V91DoiyzHzg1uAgqiT8jZ9nS96Z")
    XCTAssertEqual(try PublicKey.ofSolana("ESAAk1GBtJ4nSMaFEcPUu4tWwT1DawD52a7GRQMsCuCU"), "586Z7H2vpX9qNhN2T4e9Utugie3ogjbxzGaMtM3E6HR5")
  }

  func testSomethingElseIsNotAKey() {
    XCTAssertThrowsError(try PublicKey.ofEthereum("0x12"))
    XCTAssertThrowsError(try PublicKey.ofEthereum(String(repeating: "g", count: 64)))
    XCTAssertThrowsError(try PublicKey.ofSolana(""))
    XCTAssertThrowsError(try PublicKey.ofSolana("0OIl"))
  }
}

private struct FakeEjects: EjectCalls {
  static let keyOne = String(repeating: "0", count: 63) + "1"

  let calls: Calls
  var ethereum = keyOne

  func ejectEthereum(with _: BackupMethods, password _: String?, shares: EjectShares) async throws -> String {
    calls.names.append("eject Ethereum with \(shares.cipherText ?? "nothing")")
    return ethereum
  }

  func ejectAll(with _: BackupMethods, password _: String?, shares: EjectShares) async throws -> EjectedKeys {
    calls.names.append("eject all with \(shares.cipherText ?? "nothing")")
    return EjectedKeys(ethereum: ethereum, solana: "4GGh2VrEgkH7MVktXDJ9Wcqr6X9rdybhFQuQxYmjs67G")
  }
}

private struct FakePermission: EjectPermitting {
  let calls: Calls

  func prepareEject(with _: BackupMethods, of curves: [PortalCurve], for _: ClientResponse) async throws -> EjectShares {
    calls.names.append("allow \(curves.count)")
    return EjectShares(cipherText: "cipher", ethereum: "share", solana: "share")
  }
}

private extension AppState {
  static let ejectable = AppState(account: .demoUser, hasWallet: true, isWalletOnDevice: true, backupMethods: ["Password"])
}
