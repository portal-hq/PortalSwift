//
//  BorrowUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Borrowing through Yield.xyz. Reading costs nothing. There is no testnet, so the use cases that sign
/// spend real money.
@MainActor
func borrowUseCases(_ borrow: BorrowCalls, memory: ActionMemory, reviews: ActionReviews) -> [UseCase] {
  let lastFailure = LastFailedAction()
  let sign = { id, action in
    SignBorrowAction(id: id, borrow: borrow, memory: memory, reviews: reviews, lastFailure: lastFailure, action: action)
  }
  return [
    SingleCall("borrow.getHealth") { _ in try await borrow.health() },
    SingleCall("borrow.getIntegrations") { _ in try ["integrations": await borrow.integrations()] },
    SingleCall("borrow.getMarkets") { run in try await borrow.markets(run.borrowPlace(), offset: 0, limit: 5) },
    GetBorrowMarket(borrow: borrow),
    SingleCall("borrow.getPositions") { run in try await borrow.position(run.borrowPlace()) },
    SingleCall("borrow.getLiquidations") { run in try await borrow.liquidations(run.borrowPlace()) },
    SingleCall("borrow.getActions") { run in try await borrow.actions(on: run.input("network")) },
    sign("borrow.anyAction") { run in
      try await borrow.build(run.input("action"), actionArguments(run.input("args")), at: run.borrowPlace())
    },
    sign("borrow.loadAction") { run in try await borrow.action(run.input("actionId")) },
    sign("borrow.resumeLastFailure") { _ in
      guard let action = lastFailure.action else { throw NothingToResume() }
      return action
    }
  ]
}

struct GetBorrowMarket: UseCase {
  let id = "borrow.getMarket"
  let borrow: BorrowCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let place = try run.borrowPlace()
    let (collateral, loan) = try (run.input("collateral"), run.input("loan"))
    let listed = try await run.step("Find the market") { try await borrow.findMarket(collateral, loan, at: place) }
    return try await UseCaseOutput(run.step("Get the market") { try await borrow.market(listed.id) })
  }
}

/// Builds or loads an action, waits until the user agrees with it, then signs and sends it.
struct SignBorrowAction: UseCase {
  let id: String
  let borrow: BorrowCalls
  let memory: ActionMemory
  let reviews: ActionReviews
  let lastFailure: LastFailedAction
  let action: (RunContext) async throws -> YieldXyzBorrowAction

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let action = try await run.step("Get the action") { try await action(run) }
    let review = ActionReview(action)
    try await run.wait("Wait for your OK") { try await reviews.approve(review) }
    let result = try await run.step("Sign and send") {
      do {
        return try await borrow.sign(action, memory: memory)
      } catch let error as YieldXyzBorrowExecutionError {
        await lastFailure.keep(error.action ?? action)
        throw ActionFailed(
          reason: error.reason.rawValue, message: error.message, actionID: error.actionId, transactionID: error.transactionId,
          sentHash: error.broadcastHash, cause: error.underlyingError
        )
      }
    }
    await lastFailure.keep(nil)
    if result.status == .success { memory.forget(result.action.transactions.map(\.id)) }
    return UseCaseOutput([
      "actionId": result.actionId, "action": result.action.action, "status": result.status, "transactions": result.transactions
    ] as [String: Any])
  }
}

/// The action that failed last, until the app is closed. It has its transactions in the order in which
/// they have to be signed. A loaded one may not.
@MainActor
final class LastFailedAction {
  private(set) var action: YieldXyzBorrowAction?

  func keep(_ action: YieldXyzBorrowAction?) { self.action = action }
}

struct NothingToResume: LocalizedError {
  var errorDescription: String? {
    "No action failed since the app was opened. Load an older one by its ID."
  }
}

extension BorrowCalls {
  /// Goes through every page, because the protocol lists its markets in no useful order.
  func findMarket(_ collateral: String, _ loan: String, at place: BorrowPlace) async throws -> YieldXyzBorrowMarket {
    var offset = 0
    while true {
      let page = try await markets(place, offset: offset, limit: 100)
      if let market = page.items.first(where: { market in
        market.loanToken.symbol == loan && market.collateralTokens.contains { $0.token.symbol == collateral }
      }) { return market }
      offset += page.items.count
      guard !page.items.isEmpty, offset < page.total else { throw NoMarket(name: "\(place.integrationID), \(collateral) for \(loan),") }
    }
  }
}

private extension ActionReview {
  /// `metadata` says how safe the loan is afterwards. At a health factor of 1 the collateral is sold.
  init(_ action: YieldXyzBorrowAction) {
    let steps = action.transactions.map(\.type.rawValue).joined(separator: ", ")
    self.init(
      title: action.action.rawValue,
      details: ResultTree(action.rawArguments as Any).details + ResultTree(action.metadata as Any).details
        + [("Transactions", steps), ("Action ID", action.id)]
    )
  }
}

extension RunContext {
  nonisolated func borrowPlace() throws -> BorrowPlace {
    try BorrowPlace(integrationID: input("integration"), chainID: input("network"))
  }
}
