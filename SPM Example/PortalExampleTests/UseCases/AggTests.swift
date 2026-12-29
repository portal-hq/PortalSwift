//
//  AggTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

/// Prediction markets, with a fake Agg and waits that take no time.
@MainActor
final class AggTests: XCTestCase {
  private let agg = FakeAgg()
  private let clock = FakeClock()

  func testAnOpenOutcomeIsPickedToTrade() async throws {
    let record = try await run(useCase("agg.listEvents"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    // The first event has only a closed market.
    XCTAssertEqual(record.result?["picked"]?["outcomeId"]?.leafText, "o2")

    agg.marketStatus = "closed"
    let without = try await run(useCase("agg.listEvents"))
    XCTAssertEqual(without.reason?.hidden, "None of the events has an open market")
  }

  func testDepositAddressesAreAwaited() async throws {
    agg.readsWithoutAddresses = 2
    let record = try await run(useCase("agg.getDepositAddresses"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(clock.waits, [2, 2])
  }

  func testAChartIsAwaitedWhileAggCollectsIt() async throws {
    agg.charts = [("warming", 2000, []), ("warming", nil, []), ("ready", nil, [0.61])]
    let record = try await run(useCase("agg.getChartBars"), inputs: ["outcomeId": "o2"])
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(clock.waits, [2, 1])

    // An outcome that nobody traded has no prices. Asking again doesn't help.
    agg.charts = [("empty", nil, [])]
    let empty = try await run(useCase("agg.getChartBars"), inputs: ["outcomeId": "o2"])
    XCTAssertEqual(empty.outcome, .notRun)
  }

  func testAFillIsAwaitedAsLongAsAggAsks() async throws {
    agg.fills = [(false, 10), (false, 2500), (false, 60000), (true, 0)]
    let record = try await run(useCase("agg.paperFill"), inputs: ["quoteId": "q1"])
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(record.steps.map(\.name), ["Accept the quote", "Wait until Agg is done"])
    XCTAssertEqual(clock.waits, [0.25, 2.5, 10])
  }

  func testATradeAddsUpItsShares() async throws {
    let record = try await run(useCase("agg.buy"), inputs: ["outcomeId": "o2", "venue": "limitless", "amount": "10"])
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(record.result?["shares"]?.leafText, "20.500001")
    XCTAssertEqual(record.result?["outcomeId"]?.leafText, "o2")
    XCTAssertEqual(agg.asked, ["buy at limitless"])
  }

  func testEverythingIsWithdrawnOrAsMuchAsCanArrive() async throws {
    _ = try await run(useCase("agg.withdrawAll"))
    XCTAssertEqual(agg.asked, ["withdraw 12.5"])

    agg.asked = []
    agg.feesFit = false
    let record = try await run(useCase("agg.withdrawAll"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(agg.asked, ["withdraw 12.5", "withdraw 12.25"])
  }

  func testNothingIsWithdrawnWhileOrdersAreOpen() async throws {
    agg.open = ["1", "2"]
    let record = try await run(useCase("agg.withdrawAll"))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.reason?.hidden, "2 limit orders are open and hold money. Run Cancel open limit orders first")
    XCTAssertEqual(agg.asked, [])
  }

  /// Nobody may take the test offer, so an outcome that is sold for a cent is left out.
  func testALimitOrderIsPlacedWhereNobodyTakesItAndCancelled() async throws {
    agg.lowestAsks = ["o2": nil, "o3": 0.01, "o4": 0.4]
    let record = try await run(useCase("agg.limitOrderRoundTrip"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(agg.asked, ["offer 0.01 for 7 of o4", "cancel l1"])

    agg.lowestAsks = ["o2": 0.01]
    agg.asked = []
    let without = try await run(useCase("agg.limitOrderRoundTrip"))
    XCTAssertEqual(without.outcome, .failed)
    XCTAssertEqual(agg.asked, [])
  }

  func testAnOrderThatStaysOpenIsNamed() async throws {
    agg.lowestAsks = ["o2": 0.4]
    agg.notCancelled = ["l1"]
    let record = try await run(useCase("agg.limitOrderRoundTrip"))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.reason?.hidden.contains("Order l1 may still be open"), true, record.reason?.hidden ?? "")
  }

  func testOneOrderThatStaysOpenDoesNotKeepTheOthersOpen() async throws {
    agg.open = ["1", "2", "3"]
    agg.notCancelled = ["1"]
    let record = try await run(useCase("agg.cancelOpenLimitOrders"))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(agg.asked, ["cancel 1", "cancel 2", "cancel 3"])
    XCTAssertEqual(record.reason?.hidden.contains("Order 1 may still be open"), true, record.reason?.hidden ?? "")
  }

  func testUnitsBecomeAnAmount() {
    XCTAssertEqual(TokenAmount.amount(ofUnits: 1_500_000, decimals: 6), "1.5")
    XCTAssertEqual(TokenAmount.amount(ofUnits: 0, decimals: 6), "0")
    XCTAssertEqual(TokenAmount.amount(ofUnits: 1, decimals: 6), "0.000001")
  }

  private func useCase(_ id: String) throws -> UseCase {
    let clock = clock
    return try XCTUnwrap(aggUseCases(agg, wait: { clock.waits.append($0) }).first { $0.id == id })
  }
}

private final class FakeClock {
  var waits: [Double] = []
}

private final class FakeAgg: AggCalls {
  var asked: [String] = []
  var marketStatus = "open"
  var readsWithoutAddresses = 0

  /// The state, when to ask again and the prices, one for each time the app asks.
  var charts: [(state: String, retryAfterMs: Int?, prices: [Double])] = []
  /// Whether the trade is done, and when to ask again.
  var fills: [(done: Bool, askAgainIn: Int)] = [(true, 0)]
  var feesFit = true
  var open: [String] = []
  var notCancelled: Set<String> = []
  /// The lowest price that somebody asks for each outcome of a venue. An outcome with none has no order book.
  var lowestAsks: KeyValuePairs<String, Double?> = [:]

  func depositAddresses() async throws -> AggDepositAddresses.Ready? {
    readsWithoutAddresses -= 1
    if readsWithoutAddresses >= 0 { return nil }
    return try decode("""
    { "evmAddress": "0x\(String(repeating: "12", count: 20))", "svmAddress": "7xKX", "supportedChains": [{ "chainId": "eip155:8453", "name": "Base", "tokens": [] }] }
    """)
  }

  func events() async throws -> [AggVenueEvent] {
    try [event("e1", market("m1", status: "closed", outcomes: ["o1"])), event("e2", market("m2", status: marketStatus, outcomes: ["o2", "o3"]))]
      .map { try decode($0) }
  }

  func markets(at _: String) async throws -> [AggVenueMarket] {
    try [decode(market("m2", status: "open", outcomes: lowestAsks.map(\.key)))]
  }

  func orderbook(of outcomeID: String) async throws -> AggOutcomeOrderbook {
    guard let ask = lowestAsks.first(where: { $0.key == outcomeID })?.value else { throw NotFaked() }
    return try decode("""
    { "venueMarketOutcomeId": "\(outcomeID)", "venueMarketId": "m2", "venue": "limitless", "seq": 1, "checksum": 1, "timestamp": 1,
      "markSource": "book", "orderbook": { "bids": [], "asks": [{ "price": \(ask), "size": 10 }] } }
    """)
  }

  func accept(_ quoteID: String) async throws -> AggFill {
    try decode("{ \"quoteId\": \"\(quoteID)\", \"orderIds\": [\"1\"], \"status\": \"pending\" }")
  }

  func progress(of _: String) async throws -> AggExecutionStatus {
    let next = fills.removeFirst()
    return try decode(execution(done: next.done, askAgainIn: next.askAgainIn))
  }

  func chart(of outcomeID: String) async throws -> AggChartBars {
    let next = charts.removeFirst()
    let bars = next.prices.map { "{ \"t\": 1, \"o\": \($0), \"h\": \($0), \"l\": \($0), \"c\": \($0) }" }.joined(separator: ",")
    let retryAfter = next.retryAfterMs.map(String.init) ?? "null"
    return try decode("""
    { "venueMarketOutcomeId": "\(outcomeID)", "venue": "limitless", "resolution": "1h", "data": [\(bars)],
      "meta": { "state": "\(next.state)", "retryAfterMs": \(retryAfter), "serverTime": 1 } }
    """)
  }

  func buy(_: String, dollars _: String, at venue: String) async throws -> AggTradeResult {
    asked.append("buy at \(venue)")
    return try await AggTradeResult(quote: decode("""
    { "quoteId": "q1", "status": "ok", "expiresAt": "", "refreshAt": "", "venueMarketId": "m2", "venueMarketOutcomeId": "o2",
      "estimatedCostRaw": "1", "rawExecCost": 10, "totalFilled": 20.5, "solveTimeMs": 1, "verifyTimeMs": 1, "fills": [],
      "matchedMarkets": [], "totalCostIncFees": 10.1 }
    """), fill: accept("q1"), status: decode(execution(done: true, askAgainIn: 0)))
  }

  func withdrawable(to chainID: String) async throws -> AggWithdrawableQuote {
    try decode("""
    { "tokenSymbol": "USDC", "destinationChainId": "\(chainID)", "maxDeliverableRaw": "12250000", "rawBalanceRaw": "12500000", "decimals": 6 }
    """)
  }

  func withdraw(_ dollars: String, to chainID: String) async throws -> AggWithdrawal {
    asked.append("withdraw \(dollars)")
    guard feesFit || asked.count > 1 else {
      throw try AggError.withdrawalNotViable(preview: decode(#"{ "pricingStatus": "unviable" }"#))
    }
    return try decode("""
    { "withdrawalId": "w1", "status": "completed", "requested": { "tokenSymbol": "USDC", "amountRaw": "1" }, "completedAmountRaw": "1",
      "destination": { "chainId": "\(chainID)", "address": "0xme", "tokenSymbol": "USDC" }, "legs": [], "expected": {},
      "pricingStatus": "quoted", "sources": [] }
    """)
  }

  func placeLimitOrder(_ offer: LimitOffer) async throws -> AggLimitOrder {
    asked.append("offer \(offer.price) for \(offer.shares) of \(offer.outcomeID)")
    return try decode("""
    { "orderId": "l1", "status": "open", "venue": "limitless", "limitPriceRaw": "1", "limitSizeRaw": "1", "filledSizeRaw": "0", "remainingSizeRaw": "1" }
    """)
  }

  func cancel(_ orderID: String) async throws -> AggCancelResult {
    asked.append("cancel \(orderID)")
    if notCancelled.contains(orderID) { throw NotFaked() }
    return try decode("{ \"orderIds\": [\"\(orderID)\"], \"status\": \"cancelled\" }")
  }

  func openLimitOrders() async throws -> [AggOrder] {
    try open.map {
      try decode("""
      { "id": "\($0)", "venue": "limitless", "status": "open", "side": "buy", "amountRaw": "1", "createdAt": "", "updatedAt": "" }
      """)
    }
  }

  func connect() async throws -> AggLink { throw NotFaked() }
  func isConnected() async throws -> Bool { throw NotFaked() }
  func link() async throws -> AggLinkStatus { throw NotFaked() }
  func unlink() async throws -> AggUnlink { throw NotFaked() }
  func user() async throws -> AggUserProfile { throw NotFaked() }
  func balances(_: AggMode) async throws -> AggBalances { throw NotFaked() }
  func events(about _: String) async throws -> [AggVenueEvent] { throw NotFaked() }
  func quote(_: String, dollars _: String, at _: String) async throws -> AggQuote { throw NotFaked() }
  func sell(_: String, shares _: String) async throws -> AggTradeResult { throw NotFaked() }
  func positions() async throws -> [AggPosition] { throw NotFaked() }
  func orders() async throws -> [AggOrder] { throw NotFaked() }
  func deposit(_: String, from _: String) async throws -> AggDepositResult { throw NotFaked() }
  func previewWithdrawal(_: String, to _: String) async throws -> AggWithdrawalPreview { throw NotFaked() }
  func redeemAll() async throws -> [AggRedeemResult.OutcomeResult] { throw NotFaked() }

  private func event(_ id: String, _ market: String) -> String {
    "{ \"id\": \"\(id)\", \"externalIdentifier\": \"x\", \"title\": \"Event\", \"venue\": \"limitless\", \"categories\": [], \"venueMarkets\": [\(market)] }"
  }

  private func market(_ id: String, status: String, outcomes: [String]) -> String {
    let all = outcomes.map { "{ \"id\": \"\($0)\", \"venueMarketId\": \"\(id)\", \"label\": \"Yes\" }" }.joined(separator: ",")
    return """
    { "id": "\(id)", "venue": "limitless", "externalIdentifier": "x", "question": "Will it rain?", "status": "\(status)", "minOrderSize": 6.5,
      "tickSize": 0.001, "venueMarketOutcomes": [\(all)] }
    """
  }

  private func execution(done: Bool, askAgainIn milliseconds: Int) -> String {
    let orders = ["20500000", "1"].map {
      "{ \"orderId\": \"1\", \"venue\": \"limitless\", \"status\": \"filled\", \"updatedAt\": \"\", \"actualSharesRaw\": \"\($0)\" }"
    }
    return """
    { "quoteId": "q1", "overallState": "\(done ? "filled" : "placing")", "terminal": \(done), "pollAfterMs": \(milliseconds), "orderIds": ["1"],
      "steps": [], "orders": [\(orders.joined(separator: ","))] }
    """
  }

  private func decode<Value: Decodable>(_ json: String) throws -> Value { try JSONDecoder().decode(Value.self, from: Data(json.utf8)) }
}
