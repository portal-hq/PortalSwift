//
//  ZeroXUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

func zeroXUseCases(_ zeroX: ZeroXCalls, _ transactions: TransactionCalls) -> [UseCase] {
  [
    SingleCall("zeroX.getSources") { try await zeroX.sources(on: $0.input("network")) },
    SingleCall("zeroX.getPrice") { try await zeroX.price($0.trade()) },
    SingleCall("zeroX.getQuote") { try await zeroX.quote($0.trade()) },
    ZeroXTrade(zeroX: zeroX, transactions: transactions),
    ZeroXDeprecatedSwap(zeroX: zeroX, transactions: transactions)
  ]
}

struct ZeroXTrade: UseCase {
  let id = "zeroX.trade"
  let zeroX: ZeroXCalls
  let transactions: TransactionCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let trade = try run.trade()
    let quote = try await run.step("Get a quote") { try await zeroX.quote(trade) }
    let hash = try await run.step("Sign and send") { try await zeroX.accept(quote, chainID: trade.fromChainID) }
    try await run.step("Wait for the network") { try await transactions.waitForSuccess(of: hash, chainID: trade.fromChainID) }
    return UseCaseOutput(["txHash": hash, "outcome": TransactionOutcome.success.rawValue, "bought": quote.buyAmount ?? ""])
  }
}

/// The same trade with `PortalSwaps`, which the newer 0x calls have replaced.
struct ZeroXDeprecatedSwap: UseCase {
  let id = "zeroX.deprecatedSwap"
  let zeroX: ZeroXCalls
  let transactions: TransactionCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let trade = try run.trade()
    let sources = try await run.step("Get the sources") { try await zeroX.deprecatedSources(on: trade.fromChainID) }
    let quote = try await run.step("Get a quote") { try await zeroX.deprecatedQuote(trade) }
    let hash = try await run.step("Sign and send") { try await zeroX.accept(quote, chainID: trade.fromChainID) }
    try await run.step("Wait for the network") { try await transactions.waitForSuccess(of: hash, chainID: trade.fromChainID) }
    return UseCaseOutput(["txHash": hash, "outcome": TransactionOutcome.success.rawValue, "sources": sources.count])
  }
}
