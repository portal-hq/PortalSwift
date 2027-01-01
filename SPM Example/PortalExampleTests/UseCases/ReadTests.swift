//
//  ReadTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

/// The reads of Portal's API, and the questions to a node.
@MainActor
final class ReadTests: XCTestCase {
  private func read(_ id: String, holding balances: [FetchedBalance] = []) async throws -> RunRecord {
    let useCases = portalAPIUseCases(assets: FakeBalances(all: balances), transactions: FakeTransfers(), wallet: FakeShares())
    return try await run(XCTUnwrap(useCases.first { $0.id == id }))
  }

  /// An empty answer says nothing about the SDK, so it isn't a pass.
  func testAnEmptyReadIsNotRun() async throws {
    let empty = try await read("api.getBalances")
    XCTAssertEqual(empty.outcome, .notRun)
    XCTAssertEqual(empty.reason?.hidden, "No data to check: Balances is empty")
    let usdc = try JSONDecoder().decode(FetchedBalance.self, from: Data(#"{ "contractAddress": "0x1", "balance": "1" }"#.utf8))
    let full = try await read("api.getBalances", holding: [usdc])
    XCTAssertEqual(full.outcome, .passed, full.reason?.hidden ?? "")
  }

  func testAWalletWithoutSigningSharesFails() async throws {
    let record = try await read("api.getSigningShares")
    XCTAssertEqual(record.outcome, .failed)
  }

  func testOneLookupThatFailsDoesNotHideTheOthers() async throws {
    let transfers = FakeTransfers()
    transfers.isDown = true
    let record = try await run(GetTransactionDetails(transactions: transfers))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.steps.count, 5)
  }

  func testEveryMethodIsAskedAndABlockIsUsedThatExists() async throws {
    let provider = FakeNode()
    let record = try await run(RPCBatch(provider: provider))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(provider.asked.first?.method, "eth_getBlockByNumber")
    XCTAssertEqual(provider.asked.first { $0.method == "eth_getBlockByHash" }?.params, ["0xb10c", "false"])
    XCTAssertEqual(provider.asked.first { $0.method == "eth_getTransactionByHash" }?.params, ["0x7a"])
  }

  func testARefusalNamesItsMethod() async throws {
    let provider = FakeNode()
    provider.refused = ["eth_getLogs"]
    let record = try await run(RPCBatch(provider: provider))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.reason?.hidden.contains("eth_getLogs: The node refused: not today"), true, record.reason?.hidden ?? "")
    XCTAssertEqual(record.steps.filter { $0.outcome == .failed }.map(\.name), ["eth_getLogs"])
  }
}

private struct FakeBalances: AssetCalls {
  let all: [FetchedBalance]

  func balances(on _: String) async throws -> [FetchedBalance] { all }
}

private struct FakeShares: WalletCalls {
  func createWallet() async throws -> CreatedWallet { throw NotFaked() }
  func createSolanaWallet() async throws -> String { throw NotFaked() }
  func walletReport() async throws -> WalletReport { throw NotFaked() }
  func deleteFromDevice() async throws {}
  func signingShares() async throws -> [FetchedSharePair] { [] }
}

private final class FakeNode: ProviderCalls {
  private(set) var asked: [(method: String, params: [String])] = []
  var refused: Set<String> = []

  func address(on _: String) async throws -> String { "0x1" }

  func ask(_ method: String, _ params: [Any], chainID _: String) async throws -> NodeAnswer {
    asked.append((method, params.map { "\($0)" }))
    return refused.contains(method) ? NodeAnswer(Refusal()) : NodeAnswer(["hash": "0xb10c", "transactions": ["0x7a"]] as [String: Any])
  }

  func help(_: EthHelper, _: ETHTransactionParam, message _: String, typedData _: String) async throws -> NodeAnswer { throw NotFaked() }
  func useNetwork(_: String) async throws {}

  /// Has the fields of the SDK's own types.
  private struct Refusal {
    struct Reason {
      let message: String
    }

    let jsonrpc = "2.0"
    let result: String? = nil
    let error: Reason? = Reason(message: "not today")
  }
}
