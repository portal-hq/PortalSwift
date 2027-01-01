//
//  PerpsUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Perpetual futures through Yield.xyz. Reading costs nothing. There is no testnet, so the use cases
/// that sign spend real money.
@MainActor
func perpsUseCases(_ perps: PerpsCalls, memory: ActionMemory, reviews: ActionReviews) -> [UseCase] {
  [
    SingleCall("perps.getProviders") { _ in try ["providers": await perps.providers()] },
    SingleCall("perps.getMarkets") { run in try await perps.markets(at: run.input("provider"), limit: 5) },
    GetPerpsCandles(perps: perps),
    SingleCall("perps.getPositions") { run in try ["positions": await perps.positions(at: run.input("provider"))] },
    SingleCall("perps.getOrders") { run in try ["orders": await perps.orders(at: run.input("provider"))] },
    SingleCall("perps.getBalances") { run in try await perps.balance(at: run.input("provider")) },
    SingleCall("perps.getActivity") { run in try await perps.activity(at: run.input("provider")) },
    SingleCall("perps.getEvents") { run in try await perps.events(at: run.input("provider")) },
    SingleCall("perps.getHealth") { _ in
      let health = try await perps.health()
      return ["service": health.service, "venues": health.venues.providers] as [String: Any]
    },
    SingleCall("perps.buildApproveAgent") { run in try await perps.buildApproval(run) },
    SignPerpsAction(id: "perps.executeApproveAgent", perps: perps, memory: memory, reviews: reviews) { try await perps.buildApproval($0) },
    SignPerpsAction(id: "perps.anyAction", perps: perps, memory: memory, reviews: reviews) { run in
      let action = try run.input("action")
      let args: YieldXyzPerpsActionArgs = try actionArguments(run.input("args"))
      try checkDeposit(action, args)
      return try await perps.build(action, args, at: run.input("provider"))
    },
    SignPerpsAction(id: "perps.loadAction", perps: perps, memory: memory, reviews: reviews) { try await perps.action($0.input("actionId")) }
  ]
}

struct GetPerpsCandles: UseCase {
  let id = "perps.getCandles"
  let perps: PerpsCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let provider = try run.input("provider")
    let market = try await run.step("Find the most traded market") { try await perps.markets(at: provider, limit: 1).items.first }
    guard let market else { throw NoMarket(name: provider) }
    return try await UseCaseOutput(run.step("Get its prices") { try await perps.candles(of: market.id) })
  }
}

/// Builds or loads an action, waits until the user agrees with it, then signs and sends it.
struct SignPerpsAction: UseCase {
  let id: String
  let perps: PerpsCalls
  let memory: ActionMemory
  let reviews: ActionReviews
  let action: (RunContext) async throws -> YieldXyzPerpsAction

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let action = try await run.step("Get the action") { try await action(run) }
    let review = ActionReview(action)
    try await run.wait("Wait for your OK") { try await reviews.approve(review) }
    let result = try await run.step("Sign and send") {
      do {
        return try await perps.sign(action, memory: memory)
      } catch let error as YieldXyzPerpsExecutionError {
        throw ActionFailed(
          reason: error.reason.rawValue, message: error.message, actionID: error.actionId, transactionID: error.transactionId,
          sentHash: error.broadcastHash, cause: error.underlyingError
        )
      }
    }
    if result.status == .success { memory.forget(result.action.transactions.map(\.id)) }
    return UseCaseOutput([
      "actionId": result.actionId, "action": result.action.action, "status": result.status, "transactions": result.transactions
    ] as [String: Any])
  }
}

private extension ActionReview {
  init(_ action: YieldXyzPerpsAction) {
    let steps = action.transactions.map(\.type.rawValue).joined(separator: ", ")
    self.init(
      title: action.action.rawValue,
      details: ResultTree(action.summary as Any).details + [("Transactions", steps), ("Action ID", action.id)]
    )
  }
}

private extension PerpsCalls {
  /// An agent is a key that may trade for the wallet, so that not every order needs a signature. An app
  /// makes that key and keeps it. This address is random, so nobody can ever trade with it.
  func buildApproval(_ run: RunContext) async throws -> YieldXyzPerpsAction {
    let address = "0x" + (0 ..< 20).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    let args = YieldXyzPerpsActionArgs(agentAddress: address, agentName: "portal-example")
    return try await build(YieldXyzPerpsActionType.approveAgent.rawValue, args, at: run.input("provider"))
  }
}

/// Hyperliquid's bridge takes a deposit under 5 USDC and never credits it, so the money is gone. The
/// SDK leaves such a limit to the app.
private func checkDeposit(_ action: String, _ args: YieldXyzPerpsActionArgs) throws {
  let isFromArbitrum = args.fromToken?.network == PerpsPresets.arbitrumUSDC.network
    && args.fromToken?.address?.lowercased() == PerpsPresets.arbitrumUSDC.address?.lowercased()
  let usesBridge = args.fundingMethod == .bridge2 || (args.fundingMethod == nil && isFromArbitrum)
  guard action == YieldXyzPerpsActionType.fund.rawValue, usesBridge else { return }
  guard let amount = args.amount.flatMap(Double.init), amount >= 5 else {
    throw WrongArguments(errorDescription: "Hyperliquid never credits a deposit under 5 USDC, and the money is lost")
  }
}

struct NoMarket: LocalizedError {
  let name: String
  var errorDescription: String? { "\(name) has no such market" }
}
