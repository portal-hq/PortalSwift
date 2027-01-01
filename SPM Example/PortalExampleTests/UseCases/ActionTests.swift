//
//  ActionTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

/// Perps and Borrow actions, with fake partners.
@MainActor
final class ActionTests: XCTestCase {
  private let perps = FakePerps()
  private let borrow = FakeBorrow()
  private var isAsked = false
  private lazy var reviews = ActionReviews { [unowned self] in isAsked }
  private lazy var memory = ActionMemory(store: store)
  private let store = UserDefaults(suiteName: "ActionTests")!

  override func tearDown() {
    store.removePersistentDomain(forName: "ActionTests")
  }

  func testAnActionIsBuiltThenSigned() async throws {
    let inputs = ["action": "open", "args": #"{"marketId":"m1","amount":"4"}"#]
    let record = try await run(useCase("perps.anyAction"), inputs: inputs)
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(perps.asked, ["build open m1 4 at hyperliquid", "sign a1"])
    XCTAssertEqual(record.steps.map(\.name), ["Get the action", "Wait for your OK", "Sign and send"])
  }

  func testNothingIsSignedUntilTheUserAgrees() async throws {
    isAsked = true
    async let running = run(useCase("borrow.loadAction"), inputs: ["actionId": "a7"])
    let review = await reviews.$pending.values.first { $0 != nil } ?? nil
    XCTAssertEqual(review?.title, "supply")
    XCTAssertEqual(review?.details.map(\.label), ["Market ID", "Amount", "Predicted ltv", "Transactions", "Action ID"])
    XCTAssertEqual(borrow.asked, ["load a7"])
    reviews.cancel()
    let record = try await running
    XCTAssertEqual(record.outcome, .stopped)
    XCTAssertEqual(borrow.asked, ["load a7"])
    XCTAssertNil(reviews.pending)
  }

  func testATypoInTheArgumentsBuildsNothing() async throws {
    for (args, reason) in [
      (#"{"marketId":"m1","colateralAmount":"3"}"#, "The SDK has no argument named colateralAmount"),
      ("[]", "must be a JSON object")
    ] {
      let record = try await run(useCase("borrow.anyAction"), inputs: ["action": "supply", "args": args])
      XCTAssertEqual(record.outcome, .failed)
      XCTAssertEqual(record.reason?.hidden.contains(reason), true, record.reason?.hidden ?? "")
    }
    XCTAssertEqual(borrow.asked, [])
  }

  /// Hyperliquid would keep the money.
  func testADepositThatIsTooSmallIsRefused() async throws {
    let usdc = #""fromToken":{"network":"eip155:42161","address":"0xAF88d065e77c8cC2239327C5EDb3A432268e5831"}"#
    for args in [#"{"amount":"4.9","fundingMethod":"bridge2"}"#, "{\"amount\":\"4\",\(usdc)}", "{\(usdc)}"] {
      let record = try await run(useCase("perps.anyAction"), inputs: ["action": "fund", "args": args])
      XCTAssertEqual(record.reason?.hidden.contains("under 5 USDC"), true, args)
    }
    XCTAssertEqual(perps.asked, [])
    let record = try await run(useCase("perps.anyAction"), inputs: ["action": "fund", "args": "{\"amount\":\"5\",\(usdc)}"])
    XCTAssertEqual(record.outcome, .passed)
  }

  /// A failure says what a second try needs, and the next try goes on with the same action.
  func testAFailedActionCanBeContinued() async throws {
    let all = borrowUseCases(borrow, memory: memory, reviews: reviews)
    let resume = try XCTUnwrap(all.first { $0.id == "borrow.resumeLastFailure" })
    let before = try await run(resume)
    XCTAssertEqual(before.reason?.hidden.contains("No action failed"), true)

    borrow.failure = YieldXyzBorrowExecutionError(
      reason: .transactionFailed, message: "It stopped", actionId: "a1", transactionId: "t1", broadcastHash: "0xaa"
    )
    let failed = try await run(XCTUnwrap(all.first { $0.id == "borrow.loadAction" }), inputs: ["actionId": "a1"])
    XCTAssertEqual(failed.outcome, .failed)
    let reason = try XCTUnwrap(failed.reason?.hidden)
    for part in ["It stopped", "Action: a1", "Transaction: t1", "Already sent: 0xaa"] {
      XCTAssertTrue(reason.contains(part), reason)
    }

    borrow.failure = nil
    let continued = try await run(resume)
    XCTAssertEqual(continued.outcome, .passed, continued.reason?.hidden ?? "")
    XCTAssertEqual(borrow.asked, ["load a1", "sign a1", "sign a1"])
  }

  func testTheMemoryOutlivesTheAppAndForgetsWhatIsDone() {
    memory.keep(hash: "0xaa", of: "t1")
    memory.keep(hash: "0xbb", of: "t2")
    memory.signAgain("t2")
    let next = ActionMemory(store: store)
    XCTAssertEqual(next.hashes, ["t1": "0xaa"])
    XCTAssertFalse(next.canUseIdempotencyKeys(for: ["t1", "t2"]))
    next.forget(["t1", "t2"])
    XCTAssertEqual(next.hashes, [:])
    XCTAssertTrue(next.canUseIdempotencyKeys(for: ["t1", "t2"]))
  }

  func testPresetsFitTheMarketAndTheAccount() async throws {
    let titles = try await PerpsPresets(perps: perps).load(at: "hyperliquid").map(\.title)
    XCTAssertEqual(titles, [
      "Deposit 5 USDC from Arbitrum", "Set BTC leverage to 3", "Order BTC at half its price", "Buy BTC with 4 USDC at 3x",
      "Close the BTC position", "Protect the BTC position", "Withdraw 12.34 USDC, minus a fee of 1", "Close now"
    ])
    XCTAssertEqual(PerpsPresets.rounded(61234.56), 61235)
    XCTAssertEqual(PerpsPresets.rounded(0.01234567), 0.012346)

    let place = BorrowPlace(integrationID: "morpho-blue-borrow", chainID: "eip155:143")
    let presets = try await BorrowPresets(borrow: borrow).load(at: place)
    // The protocol doesn't offer to supply and borrow in one action.
    XCTAssertEqual(presets.map(\.title), ["Supply 30 WMON", "Borrow 0.2 USDC", "Repay all USDC", "Withdraw 12.5 WMON"])
    XCTAssertEqual(presets.last?.inputs["action"], "withdraw")
    let args: YieldXyzBorrowActionArguments = try actionArguments(XCTUnwrap(presets.last?.inputs["args"]))
    XCTAssertEqual(args, YieldXyzBorrowActionArguments(marketId: "m2", amount: "12.5"))
  }

  private func useCase(_ id: String) throws -> UseCase {
    let all = perpsUseCases(perps, memory: memory, reviews: reviews) + borrowUseCases(borrow, memory: memory, reviews: reviews)
    return try XCTUnwrap(all.first { $0.id == id })
  }
}

private final class FakePerps: PerpsCalls {
  private(set) var asked: [String] = []

  func providers() async throws -> [YieldXyzPerpsProvider] { [] }
  func markets(at _: String, limit _: Int) async throws -> YieldXyzPerpsPage<YieldXyzPerpsMarket> {
    try page([market("m0", "ETH"), market("m1", "BTC")])
  }

  func candles(of _: String) async throws -> YieldXyzPerpsCandles { throw URLError(.badURL) }
  func positions(at _: String) async throws -> [YieldXyzPerpsPosition] {
    try decode("""
    [{"marketId":"m1","side":"long","size":"0.1","entryPrice":100,"markPrice":100,"leverage":3,"marginMode":"isolated","margin":4,
    "unrealizedPnl":0,"funding":0,"liquidationPrice":70,"pendingActions":[{"type":"close","label":"Close now","args":{"marketId":"m1"}}]}]
    """)
  }

  /// As for a user who never deposited.
  func orders(at _: String) async throws -> [YieldXyzPerpsOrder] { throw URLError(.badServerResponse) }
  func balance(at _: String) async throws -> YieldXyzPerpsBalance {
    try decode("""
    {"providerId":"hyperliquid","collateral":{"symbol":"USDC","network":"arbitrum"},"accountValue":20,"usedMargin":0,
    "availableBalance":12.349,"unrealizedPnl":0}
    """)
  }

  func activity(at _: String) async throws -> YieldXyzPerpsPage<YieldXyzPerpsActivityItem> { throw URLError(.badURL) }
  func events(at _: String) async throws -> YieldXyzPerpsPage<YieldXyzPerpsEvent> { throw URLError(.badURL) }
  func health() async throws -> (service: YieldXyzPerpsHealth, venues: YieldXyzPerpsProvidersHealth) { throw URLError(.badURL) }

  func build(_ action: String, _ args: YieldXyzPerpsActionArgs, at providerID: String) async throws -> YieldXyzPerpsAction {
    asked.append("build \(action) \(args.marketId ?? "-") \(args.amount ?? "-") at \(providerID)")
    return try await self.action("a1")
  }

  func action(_ id: String) async throws -> YieldXyzPerpsAction {
    try decode("""
    {"id":"\(id)","providerId":"hyperliquid","action":"open","status":"CREATED","transactions":[],"createdAt":"2026-12-29T00:00:00Z"}
    """)
  }

  func sign(_ action: YieldXyzPerpsAction, memory _: ActionMemory) async throws -> YieldXyzPerpsExecutionResult {
    asked.append("sign \(action.id)")
    return YieldXyzPerpsExecutionResult(actionId: action.id, action: action, status: .success, transactions: [])
  }

  private func market(_ id: String, _ symbol: String) -> String {
    """
    {"id":"\(id)","providerId":"hyperliquid","baseAsset":{"symbol":"\(symbol)","network":"x"},"quoteAsset":{"symbol":"USDC","network":"x"},
    "leverageRange":[1,40],"supportedMarginModes":["isolated"],"markPrice":100,"oraclePrice":100,"priceChange24h":0,
    "priceChangePercent24h":0,"volume24h":1,"openInterest":1,"fundingRate":"0","fundingRateIntervalHours":1,"minSize":0.001,
    "metadata":{"name":"\(symbol)"}}
    """
  }
}

private final class FakeBorrow: BorrowCalls {
  private(set) var asked: [String] = []
  var failure: YieldXyzBorrowExecutionError?

  func health() async throws -> YieldXyzBorrowHealthStatus { throw URLError(.badURL) }
  func integrations() async throws -> [YieldXyzBorrowIntegration] {
    let actions = ["supply", "borrow", "repay", "withdraw"].map { #"{"id":"\#($0)","label":"","schema":{}}"# }.joined(separator: ",")
    return try decode("""
    [{"id":"morpho-blue-borrow","providerId":"morpho","name":"Morpho","networks":["eip155:143"],
    "metadata":{"description":"","externalLink":"","logoURI":""},"actions":[\(actions)]}]
    """)
  }

  /// The market is on the second page.
  func markets(_: BorrowPlace, offset: Int, limit _: Int) async throws -> YieldXyzBorrowPage<YieldXyzBorrowMarket> {
    try page([offset == 0 ? market("m1", "WETH") : market("m2", "WMON")], total: 2)
  }

  func market(_ id: String) async throws -> YieldXyzBorrowMarket { try decode(market(id, "WMON")) }
  func position(_: BorrowPlace) async throws -> YieldXyzBorrowPosition {
    try decode("""
    {"address":"0x1","integrationId":"morpho-blue-borrow","network":"eip155:143","totalSuppliedUsd":"1","totalCollateralUsd":"1",
    "totalBorrowedUsd":"0","netWorthUsd":"1","currentLtv":"0","netApy":"0","debtBalances":[],"supplyBalances":[{"marketId":"m2",
    "tokenAddress":"0x2","tokenSymbol":"WMON","balance":"12.5","balanceRaw":"1","balanceUsd":"1","apy":"0","pendingActions":[],"isCollateral":true}]}
    """)
  }

  func liquidations(_: BorrowPlace) async throws -> YieldXyzBorrowPage<YieldXyzBorrowLiquidation> { throw URLError(.badURL) }
  func actions(on _: String) async throws -> YieldXyzBorrowPage<YieldXyzBorrowAction> { throw URLError(.badURL) }
  func build(_ action: String, _: YieldXyzBorrowActionArguments, at _: BorrowPlace) async throws -> YieldXyzBorrowAction {
    asked.append("build \(action)")
    return try loaded("a1")
  }

  func action(_ id: String) async throws -> YieldXyzBorrowAction {
    asked.append("load \(id)")
    return try loaded(id)
  }

  func sign(_ action: YieldXyzBorrowAction, memory _: ActionMemory) async throws -> YieldXyzBorrowExecutionResult {
    asked.append("sign \(action.id)")
    if let failure { throw failure }
    return YieldXyzBorrowExecutionResult(actionId: action.id, action: action, status: .success, transactions: [])
  }

  private func loaded(_ id: String) throws -> YieldXyzBorrowAction {
    try decode("""
    {"id":"\(id)","integrationId":"morpho-blue-borrow","action":"supply","address":"0x1","status":"CREATED","transactions":[],
    "hasNextStep":false,"currentStep":1,"totalSteps":1,"rawArguments":{"marketId":"m2","amount":"30"},"createdAt":"2026-12-29T00:00:00Z",
    "metadata":{"currentLtv":"","predictedLtv":"0.4","liquidationThreshold":"","predictedTotalSupplyUsd":"","predictedTotalDebtUsd":""}}
    """)
  }

  private func market(_ id: String, _ collateral: String) -> String {
    let amounts = ["totalSupply", "totalSupplyRaw", "totalBorrow", "totalBorrowRaw", "availableLiquidity", "availableLiquidityRaw",
                   "utilizationRate", "loanTokenPriceUsd", "supplyCollateralFeeBps", "originationFeeBps", "borrowRate"]
    return """
    {"id":"\(id)","integrationId":"morpho-blue-borrow","network":"eip155:143","type":"isolated","poolAddress":"0x3","isBorrowEnabled":true,
    "loanToken":{"symbol":"USDC","name":"USDC","decimals":6},"collateralTokens":[{"token":{"symbol":"\(collateral)","name":"","decimals":18},
    "priceUsd":"1","maxLtv":"0.7","liquidationThreshold":"0.8","liquidationPenalty":"0","supplyRate":"0"}],
    \(amounts.map { "\"\($0)\":\"0\"" }.joined(separator: ","))}
    """
  }
}

private func decode<Value: Decodable>(_ json: String) throws -> Value {
  try JSONDecoder().decode(Value.self, from: Data(json.utf8))
}

private func page<Page: Decodable>(_ items: [String], total: Int? = nil) throws -> Page {
  try decode(#"{"items":[\#(items.joined(separator: ","))],"total":\#(total ?? items.count),"offset":0,"limit":100}"#)
}
