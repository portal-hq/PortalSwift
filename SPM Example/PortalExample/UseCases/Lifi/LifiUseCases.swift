//
//  LifiUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

func lifiUseCases(_ lifi: LifiCalls, _ transactions: TransactionCalls) -> [UseCase] {
  [
    SingleCall("lifi.getQuote") { try await lifi.quote($0.trade()) },
    SingleCall("lifi.getRoutes") { try await ["routes": lifi.routes($0.trade())] },
    SingleCall("lifi.getStatus") { try await lifi.status(of: $0.input("txHash"), from: $0.input("network")) },
    LifiQuoteAndSend(lifi: lifi, transactions: transactions),
    LifiRoutesAndSend(lifi: lifi, transactions: transactions),
    LifiTradeAsset(lifi: lifi, transactions: transactions)
  ]
}

extension RunContext {
  /// The trade that the inputs describe. Without a second network, it stays on the first.
  nonisolated func trade() throws -> Trade {
    let network = try input("network")
    guard let decimals = try Int(input("decimals")) else { throw TokenAmountError(amount: inputs["decimals"] ?? "", decimals: 0) }
    return try Trade(
      fromChainID: network,
      toChainID: (try? input("toNetwork")) ?? network,
      fromToken: input("sell"),
      toToken: input("buy"),
      amount: TokenAmount.smallestUnits(input("amount"), decimals: decimals)
    )
  }
}

/// Takes the best offer.
struct LifiQuoteAndSend: UseCase {
  let id = "lifi.quoteAndSend"
  let lifi: LifiCalls
  let transactions: TransactionCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let trade = try run.trade()
    let quote = try await run.step("Get a quote") { try await lifi.quote(trade) }
    let hash = try await run.step("Sign and send") { try await lifi.send(quote) }
    try await run.step("Wait for the network") { try await transactions.waitForSuccess(of: hash, chainID: trade.fromChainID) }
    return UseCaseOutput(["txHash": hash, "outcome": TransactionOutcome.success.rawValue, "bought": quote.estimate?.toAmount ?? ""])
  }
}

/// Takes the recommended route, one step after the other. A bridge has more than one.
struct LifiRoutesAndSend: UseCase {
  let id = "lifi.routesAndSend"
  let lifi: LifiCalls
  let transactions: TransactionCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let trade = try run.trade()
    let routes = try await run.step("Find the routes") { try await lifi.routes(trade) }
    guard let route = routes.first, !route.steps.isEmpty else { throw LifiError.noRoute }

    var hashes: [String] = []
    var arrival: LifiStatusRawResponse?
    for (index, step) in route.steps.enumerated() {
      let name = "Step \(index + 1) of \(route.steps.count)"
      let chainID = step.action.fromChainId
      let hash = try await run.step("\(name): sign and send") { try await lifi.send(lifi.prepared(step)) }
      hashes.append(hash)
      try await run.step("\(name): wait for the network") { try await transactions.waitForSuccess(of: hash, chainID: chainID) }
      arrival = try await run.step("\(name): wait for LiFi") { try await lifi.arrival(of: hash, from: chainID) }
    }
    return UseCaseOutput([
      "txHash": hashes.last ?? "",
      "outcome": TransactionOutcome.success.rawValue,
      "status": arrival?.status.rawValue ?? "",
      "allHashes": hashes
    ])
  }
}

/// The whole trade in one call. The SDK reports each step on the way.
struct LifiTradeAsset: UseCase {
  let id = "lifi.tradeAsset"
  let lifi: LifiCalls
  let transactions: TransactionCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let trade = try run.trade()
    let sent = try await run.step("Trade") { try await lifi.trade(trade) }
    return try await UseCaseOutput(sent.result(run, transactions, trade.fromChainID))
  }
}
