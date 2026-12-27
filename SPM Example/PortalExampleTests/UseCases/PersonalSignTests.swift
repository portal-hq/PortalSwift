//
//  PersonalSignTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class PersonalSignTests: XCTestCase {
  private func outcome(_ signing: FakeSigning) async throws -> RunRecord? {
    let entry = try XCTUnwrap(ExampleSpec(bundle: .main).catalog.entry("signing.personalSign"))
    let runner = UseCaseRunner(
      useCases: [PersonalSign(signing: signing)], masker: Masker(), log: FakeLog(), appState: { .ready }, config: { .sample }
    )
    let progress = runner.start(entry, inputs: ["message": "Hello", "network": "eip155:10143"])
    for await record in progress.$record.values where record != nil {
      return record
    }
    return nil
  }

  func testPassesWhenTheWalletSigned() async throws {
    let record = try await outcome(FakeSigning())
    XCTAssertEqual(record?.outcome, .passed)
    XCTAssertEqual(record?.steps.count, 2)
  }

  func testFailsWhenAnotherAddressSigned() async throws {
    let record = try await outcome(FakeSigning(signer: "0x0000000000000000000000000000000000000002"))
    XCTAssertEqual(record?.outcome, .failed)
    XCTAssertEqual(record?.reason?.hidden.hasPrefix("Check failed: Signer is the expected signer."), true)
  }
}
