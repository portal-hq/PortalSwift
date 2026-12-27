//
//  SigningTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class SigningTests: XCTestCase {
  private func checkedCases(_ signing: FakeSigning) -> [UseCase] {
    [PersonalSign(signing: signing), EthSign(signing: signing), SignTypedData(signing: signing), RawSign(signing: signing)]
  }

  func testPassesWhenTheWalletSigned() async throws {
    for useCase in checkedCases(FakeSigning()) {
      let record = try await run(useCase)
      XCTAssertEqual(record.outcome, .passed, useCase.id)
      XCTAssertEqual(record.steps.count, 2, useCase.id)
    }
  }

  func testFailsWhenAnotherAddressSigned() async throws {
    for useCase in checkedCases(FakeSigning(signer: "0x0000000000000000000000000000000000000002")) {
      let record = try await run(useCase)
      XCTAssertEqual(record.outcome, .failed, useCase.id)
      XCTAssertEqual(record.reason?.hidden.hasPrefix("Check failed: Signer is the expected signer."), true, useCase.id)
    }
  }

  func testASignedTransactionHasToPayTheRecipient() async throws {
    let recipient = "0x4cd042bba0da4b3f37ea36e8a2737dce2ed70db7"
    let good = FakeSigning(signedTransaction: String(repeating: "ab", count: 90) + recipient.dropFirst(2))
    let passed = try await run(SignTransaction(signing: good), inputs: ["to": recipient.uppercased().replacingOccurrences(of: "0X", with: "0x")])
    XCTAssertEqual(passed.outcome, .passed)
    let failed = try await run(SignTransaction(signing: FakeSigning()))
    XCTAssertEqual(failed.outcome, .failed)
  }

  func testAccountKindsAreKeptApart() async throws {
    var smart = AppState.ready
    smart.isAccountAbstracted = true
    let operation = SignUserOperation(signing: FakeSigning()), transaction = SignTransaction(signing: FakeSigning())
    let onSmart = try await run(operation, in: smart)
    XCTAssertEqual(onSmart.outcome, .passed)
    let onNormal = try await run(operation)
    XCTAssertEqual(onNormal.outcome, .notRun)
    let transactionOnSmart = try await run(transaction, in: smart)
    XCTAssertEqual(transactionOnSmart.reason?.hidden, "Needs a normal account")
  }
}
