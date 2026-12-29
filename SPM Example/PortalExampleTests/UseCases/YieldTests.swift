//
//  YieldTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

/// Earning through Yield.xyz, with a fake partner.
@MainActor
final class YieldTests: XCTestCase {
  private let transfers = FakeTransfers()
  private let yields = FakeYields()

  func testADepositPassesOnlyWhenTheSDKSaysItWorked() async throws {
    let deposit = try await run(useCase("yield.deposit"))
    XCTAssertEqual(deposit.outcome, .passed, deposit.reason?.hidden ?? "")
    XCTAssertEqual(yields.asked, ["deposit 0.02 into ethereum-sepolia-link-aave-v3-lending"])

    yields.status = .partialSuccess
    let partial = try await run(useCase("yield.deposit"))
    XCTAssertEqual(partial.outcome, .failed)
  }

  func testAWithdrawalNamesTheYield() async throws {
    let record = try await run(useCase("yield.withdraw"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(yields.asked, ["withdraw 0.01 from ethereum-sepolia-link-aave-v3-lending"])
  }

  /// The old app reported this one as passed as soon as the transactions were written.
  func testEnteringSendsEveryTransactionInOrder() async throws {
    let record = try await run(useCase("yield.enter"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(record.steps.map(\.name), ["Build the transactions", "Approve", "Supply"])
    XCTAssertEqual(yields.asked.suffix(2), ["send approve", "send supply"])
  }

  func testATransactionThatTheNetworkRejectsStopsTheRest() async throws {
    transfers.outcome = .failed
    let record = try await run(useCase("yield.exit"))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(yields.asked.last, "send approve")
  }

  func testAYieldThatWritesNoTransactionsFails() async throws {
    yields.built = []
    let record = try await run(useCase("yield.enter"))
    XCTAssertEqual(record.outcome, .failed)
  }

  func testAPositionThatOffersNothingIsNotAFailure() async throws {
    let nothing = try await run(useCase("yield.manage"))
    XCTAssertEqual(nothing.outcome, .notRun)

    yields.offers = true
    let claimed = try await run(useCase("yield.manage"))
    XCTAssertEqual(claimed.outcome, .passed, claimed.reason?.hidden ?? "")
    XCTAssertEqual(yields.asked.first, "manage CLAIM_REWARDS")
  }

  func testThePositionsComeWithTheLatestTransaction() async throws {
    let record = try await run(useCase("yield.getPositions"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(record.steps.map(\.name), ["Read the positions", "Read the history", "Look up the latest transaction"])
    XCTAssertEqual(yields.asked, ["transaction approve"])
  }

  private func useCase(_ id: String) throws -> UseCase {
    try XCTUnwrap(yieldUseCases(yields, transfers).first { $0.id == id })
  }
}

private final class FakeYields: YieldCalls {
  private(set) var asked: [String] = []
  var status = YieldSubmitResultStatus.success
  var offers = false
  var built = [written("approve", "Approve"), written("supply", "Supply")]
  private let yieldID = "ethereum-sepolia-link-aave-v3-lending"

  func discover(on _: String, limit: Int) async throws -> YieldXyzGetYieldsRawResponse {
    YieldXyzGetYieldsRawResponse(items: [], limit: limit, offset: 0, total: 0)
  }

  func positions(on chainID: String) async throws -> [YieldXyzGetBalancesItem] {
    let token = YieldXyzBalanceToken(address: "0x1", symbol: "LINK", name: "Chainlink", decimals: 18, network: chainID)
    let claim = try JSONDecoder().decode(
      YieldXyzBalancePendingAction.self, from: Data(#"{ "intent": "manage", "type": "CLAIM_REWARDS", "passthrough": "p" }"#.utf8)
    )
    let balance = YieldXyzBalance(
      address: "0x2", amount: "0.02", amountRaw: "2", type: "active", token: token, pendingActions: offers ? [claim] : []
    )
    return [YieldXyzGetBalancesItem(yieldId: yieldID, balances: [balance])]
  }

  func history(on _: String) async throws -> [YieldXyzEnterRawResponse] {
    [YieldXyzEnterRawResponse(
      id: "1", intent: .enter, type: .STAKE, yieldId: yieldID, address: "0x2", transactions: built,
      executionPattern: .synchronous, createdAt: "2026-12-29", status: .SUCCESS
    )]
  }

  func transaction(_ id: String) async throws -> YieldXyzGetTransactionRawResponse {
    asked.append("transaction \(id)")
    return YieldXyzGetTransactionRawResponse(
      id: id, title: "Approve", network: "eip155:11155111", status: .CONFIRMED, type: .APPROVAL, createdAt: "2026-12-29", stepIndex: 0
    )
  }

  func validators(of _: String) async throws -> [YieldXyzValidator] { [] }

  func deposit(_ amount: String, into yieldID: String) async throws -> SubmittedYield {
    asked.append("deposit \(amount) into \(yieldID)")
    return SubmittedYield(yieldID: yieldID, status: status, sent: SentTransactions(hashes: [.sampleHash]))
  }

  func withdraw(_ amount: String, from yieldID: String) async throws -> SubmittedYield {
    asked.append("withdraw \(amount) from \(yieldID)")
    return SubmittedYield(yieldID: yieldID, status: status, sent: SentTransactions(hashes: [.sampleHash]))
  }

  func enter(_: String, amount _: String, chainID _: String) async throws -> [YieldXyzActionTransaction] { built }
  func exit(_: String, amount _: String, chainID _: String) async throws -> [YieldXyzActionTransaction] { built }

  func manage(_ pending: YieldXyzBalancePendingAction, of _: String, chainID _: String) async throws -> [YieldXyzActionTransaction] {
    asked.append("manage \(pending.type.rawValue)")
    return built
  }

  func send(_ transaction: YieldXyzActionTransaction, chainID _: String) async throws -> String {
    asked.append("send \(transaction.id)")
    return .sampleHash
  }
}

/// A transaction that Yield.xyz wrote for the wallet to sign.
private func written(_ id: String, _ title: String) -> YieldXyzActionTransaction {
  YieldXyzActionTransaction(
    id: id, title: title, network: "eip155:11155111", status: .CREATED, type: .SUPPLY, createdAt: "2026-12-29", stepIndex: 0
  )
}
