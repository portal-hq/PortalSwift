//
//  TradingTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

/// Trading through LiFi and 0x, with fake partners.
@MainActor
final class TradingTests: XCTestCase {
  private let transfers = FakeTransfers()
  private let lifi = FakeLifi()
  private let zeroX = FakeZeroX()

  func testAnAmountBecomesTheSmallestUnits() throws {
    XCTAssertEqual(try TokenAmount.smallestUnits("0.1", decimals: 18), "100000000000000000")
    XCTAssertEqual(try TokenAmount.smallestUnits("12", decimals: 6), "12000000")
    XCTAssertEqual(try TokenAmount.smallestUnits(".5", decimals: 1), "5")
    XCTAssertEqual(try TokenAmount.smallestUnits("0", decimals: 18), "0")
    for wrong in ["", ".", "1.2.3", "-1", "1,5", "1e3", "0.1234567"] {
      XCTAssertThrowsError(try TokenAmount.smallestUnits(wrong, decimals: 6), wrong)
    }
  }

  func testATradeStaysOnItsNetworkUnlessThereIsAnother() async throws {
    _ = try await run(useCase("lifi.getQuote"))
    XCTAssertEqual(lifi.asked, ["quote 100000000000000000 MON on eip155:143 for USDC on eip155:143"])
    let bridged = try await run(useCase("lifi.getQuote"), inputs: ["toNetwork": "eip155:8453"])
    XCTAssertNotEqual(bridged.outcome, .notRun)
    XCTAssertEqual(lifi.asked.last, "quote 100000000000000000 MON on eip155:143 for USDC on eip155:8453")
  }

  func testARouteIsFollowedStepByStep() async throws {
    let record = try await run(useCase("lifi.routesAndSend"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(record.steps.map(\.name), [
      "Find the routes",
      "Step 1 of 2: sign and send", "Step 1 of 2: wait for the network", "Step 1 of 2: wait for LiFi",
      "Step 2 of 2: sign and send", "Step 2 of 2: wait for the network", "Step 2 of 2: wait for LiFi"
    ])
    XCTAssertEqual(lifi.asked.suffix(6), ["prepare 1", "send 1", "arrival", "prepare 2", "send 2", "arrival"])
  }

  func testATradeWithoutARouteFails() async throws {
    lifi.steps = 0
    let record = try await run(useCase("lifi.routesAndSend"))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.reason?.hidden.contains("LiFi found no route"), true)
  }

  /// The network can still reject a transaction that was sent.
  func testATradeThatTheNetworkRejectsFails() async throws {
    transfers.outcome = .failed
    for id in ["lifi.quoteAndSend", "lifi.routesAndSend", "lifi.tradeAsset", "zeroX.trade", "zeroX.deprecatedSwap"] {
      let record = try await run(useCase(id))
      XCTAssertEqual(record.outcome, .failed, id)
    }
    XCTAssertFalse(lifi.asked.contains("prepare 2"))
  }

  func testEveryTradePassesWhenTheNetworkAcceptsIt() async throws {
    for id in ["lifi.quoteAndSend", "lifi.tradeAsset", "zeroX.trade", "zeroX.deprecatedSwap"] {
      let record = try await run(useCase(id))
      XCTAssertEqual(record.outcome, .passed, "\(id): \(record.reason?.hidden ?? "")")
    }
  }

  private func useCase(_ id: String) throws -> UseCase {
    let all = lifiUseCases(lifi, transfers) + zeroXUseCases(zeroX, transfers)
    return try XCTUnwrap(all.first { $0.id == id })
  }
}

private final class FakeLifi: LifiCalls {
  private(set) var asked: [String] = []
  var steps = 2

  func quote(_ trade: Trade) async throws -> LifiStep {
    asked.append("quote \(trade.amount) \(trade.fromToken) on \(trade.fromChainID) for \(trade.toToken) on \(trade.toChainID)")
    return try step("1")
  }

  func routes(_ trade: Trade) async throws -> [LifiRoute] {
    let all = (0 ..< steps).map { stepJSON("\($0 + 1)") }.joined(separator: ",")
    let sides = #""fromChainId": "\#(trade.fromChainID)", "fromToken": \#(tokenJSON), "toChainId": "\#(trade.toChainID)", "toToken": \#(tokenJSON)"#
    let amounts = #""fromAmount": "\#(trade.amount)", "fromAmountUSD": "1", "toAmount": "2100", "toAmountMin": "2000", "toAmountUSD": "1""#
    return try [decode("{ \"id\": \"r\", \(sides), \(amounts), \"steps\": [\(all)] }")]
  }

  func prepared(_ step: LifiStep) async throws -> LifiStep {
    asked.append("prepare \(step.id)")
    return step
  }

  func send(_ step: LifiStep) async throws -> String {
    asked.append("send \(step.id)")
    return .sampleHash
  }

  func status(of _: String, from _: String) async throws -> LifiStatusRawResponse { try arrived() }

  func arrival(of _: String, from _: String) async throws -> LifiStatusRawResponse {
    asked.append("arrival")
    return try arrived()
  }

  func trade(_: Trade) async throws -> SentTransactions { SentTransactions(hashes: [.sampleHash], progress: ["complete"]) }

  private let tokenJSON = #"{ "address": "0x1", "symbol": "USDC", "decimals": 6, "chainId": "eip155:143", "name": "USD Coin" }"#

  private func step(_ id: String) throws -> LifiStep { try decode(stepJSON(id)) }

  private func stepJSON(_ id: String) -> String {
    let action = """
    { "fromChainId": "eip155:143", "fromAmount": "1", "fromToken": \(tokenJSON), "toChainId": "eip155:143", "toToken": \(tokenJSON) }
    """
    return #"{ "id": "\#(id)", "type": "swap", "tool": "kyberswap", "action": \#(action) }"#
  }

  private func arrived() throws -> LifiStatusRawResponse {
    let sending = #"{ "txHash": "0x1", "txLink": "", "amount": "1", "token": \#(tokenJSON), "chainId": "eip155:143" }"#
    return try decode(#"{ "status": "DONE", "tool": "kyberswap", "sending": \#(sending) }"#)
  }
}

private final class FakeZeroX: ZeroXCalls {
  private let transaction = ZeroXTransaction(data: "0x", from: "0x1", gas: "1", gasPrice: "1", to: "0x2", value: "1")

  func sources(on _: String) async throws -> ZeroXSourcesRawResponse { ZeroXSourcesRawResponse(sources: ["Uniswap_V3"], zid: "0x1") }
  func price(_ trade: Trade) async throws -> ZeroXPriceRawResponse { ZeroXPriceRawResponse(buyAmount: "2100", sellAmount: trade.amount) }
  func quote(_ trade: Trade) async throws -> ZeroXQuoteRawResponse {
    ZeroXQuoteRawResponse(buyAmount: "2100", sellAmount: trade.amount, transaction: transaction)
  }

  func accept(_: ZeroXQuoteRawResponse, chainID _: String) async throws -> String { .sampleHash }
  func deprecatedSources(on _: String) async throws -> [String: String] { ["Uniswap_V3": "1"] }
  func deprecatedQuote(_: Trade) async throws -> Quote {
    try decode(#"{ "allowanceTarget": "0x3", "cost": 0, "transaction": { "from": "0x1", "to": "0x2", "value": "0x1", "data": "0x" } }"#)
  }

  func accept(_: Quote, chainID _: String) async throws -> String { .sampleHash }
}

private func decode<Value: Decodable>(_ json: String) throws -> Value {
  try JSONDecoder().decode(Value.self, from: Data(json.utf8))
}
