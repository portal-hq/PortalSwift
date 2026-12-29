//
//  ScanTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

/// The scans of Hypernative and Blockaid.
@MainActor
final class ScanTests: XCTestCase {
  func testAllFourTransactionsAreScanned() async throws {
    let scanner = FakeHypernative()
    let record = try await run(ScanTransactions(hypernative: scanner))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(record.steps.map(\.outcome), [.passed, .passed, .passed, .passed])
    XCTAssertEqual(scanner.asked.count, 4)
    XCTAssertTrue(scanner.asked[0].hasPrefix("transaction 0x095ea7b3"))
    XCTAssertEqual(scanner.asked[1], "transaction 0x")
  }

  /// The old apps reported this one as passed whatever the scanner said.
  func testAScannerThatCallsEverythingSafeFails() async throws {
    let scanner = FakeHypernative()
    scanner.verdict = "accept"
    let record = try await run(ScanTransactions(hypernative: scanner))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.checks.filter { !$0.passed }.count, 1)
  }

  func testAScanWithoutAnAnswerFailsWithTheReason() async throws {
    let scanner = FakeHypernative()
    scanner.problem = ScanError.noAnswer("Unknown chain")
    let record = try await run(ScanTransactions(hypernative: scanner))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertTrue(record.reason?.hidden.contains("The scan gave no answer: Unknown chain") == true, record.reason?.hidden ?? "")
  }

  func testSeveralAddressesGoInOneInput() async throws {
    let scanner = FakeHypernative()
    let scan = try XCTUnwrap(hypernativeUseCases(scanner).first { $0.id == "hypernative.scanAddresses" })
    let record = try await run(scan, inputs: ["addresses": " 0x1,0x2\n0x3 "])
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(scanner.asked, ["addresses 0x1 0x2 0x3"])
  }

  func testAMaliciousWebsiteFails() async throws {
    let scanner = FakeHypernative()
    scanner.isMalicious = true
    let scan = try XCTUnwrap(hypernativeUseCases(scanner).first { $0.id == "hypernative.scanUrl" })
    let record = try await run(scan)
    XCTAssertEqual(record.outcome, .failed)
  }

  func testBlockaidGetsTheTransactionAsItWasTyped() async throws {
    let scanner = FakeBlockaid()
    let scan = try XCTUnwrap(blockaidUseCases(scanner).first { $0.id == "blockaid.scanEvmTx" })
    let record = try await run(scan, inputs: ["from": "0x1", "to": "0x2", "data": "0x3", "value": "0x4"])
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(scanner.asked, ["from 0x1 to 0x2 data 0x3 value 0x4 on eip155:1"])

    scanner.verdict = "Malicious"
    let malicious = try await run(scan)
    XCTAssertEqual(malicious.outcome, .failed)
  }
}

/// The SDK's answers have no public initializers, so they are read from JSON, as in real life.
private func answer<Answer: Decodable>(_ json: String) throws -> Answer {
  try JSONDecoder().decode(Answer.self, from: Data(json.utf8))
}

private final class FakeHypernative: HypernativeCalls {
  private(set) var asked: [String] = []
  var verdict = "deny"
  var isMalicious = false
  var problem: Error?

  func scanTransaction(from _: String, to _: String, input: String, chainID _: String) async throws -> ScanEVMRiskData {
    asked.append("transaction \(input)")
    if let problem { throw problem }
    return try answer(#"{ "recommendation": "\#(input == "0x" ? "accept" : verdict)" }"#)
  }

  func scanTypedData(_: String, signer _: String, chainID _: String) async throws -> ScanEip712RiskData {
    asked.append("typed data")
    return try answer(#"{ "recommendation": "deny" }"#)
  }

  func scanSolanaTransaction(_: String) async throws -> ScanSolanaRiskData {
    asked.append("solana")
    return try answer(#"{ "recommendation": "accept" }"#)
  }

  func scanAddresses(_ addresses: [String]) async throws -> [ScanAddressesItem] {
    asked.append("addresses \(addresses.joined(separator: " "))")
    return try addresses.map { try answer(#"{ "address": "\#($0)", "recommendation": "Deny", "severity": "High" }"#) }
  }

  func scanNFTs(_: [String], chainID _: String) async throws -> [ScanNftsResponseItem] { [] }
  func scanTokens(_: [String], chainID _: String) async throws -> [ScanTokensResponseItem] { [] }
  func scanURL(_: String) async throws -> ScanUrlDataContent { try answer(#"{ "isMalicious": \#(isMalicious) }"#) }
}

private final class FakeBlockaid: BlockaidCalls {
  private(set) var asked: [String] = []
  var verdict = "Benign"

  func scanTransaction(
    from sender: String, to recipient: String, data: String, value: String, chainID: String
  ) async throws -> BlockaidScanEVMRawResponse {
    asked.append("from \(sender) to \(recipient) data \(data) value \(value) on \(chainID)")
    return try answer("""
    {
      "validation": { "status": "Success", "result_type": "\(verdict)" }, "simulation": { "status": "Success" },
      "block": "1", "chain": "ethereum"
    }
    """)
  }

  func scanSolanaTransaction(_: String, account _: String, chainID _: String) async throws -> BlockaidSolanaResult { try answer("{}") }
  func scanAddress(_: String, chainID _: String) async throws -> BlockaidScanAddressRawResponse { try answer(#"{ "result_type": "Benign" }"#) }
  func scanTokens(_: [String], chainID _: String) async throws -> [BlockaidTokenResult] { [] }
  func scanURL(_: String) async throws -> BlockaidScanURLRawResponse { try answer(#"{ "status": "hit" }"#) }
}
