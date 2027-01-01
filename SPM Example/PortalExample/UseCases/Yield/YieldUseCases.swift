//
//  YieldUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

func yieldUseCases(_ yields: YieldCalls, _ transactions: TransactionCalls) -> [UseCase] {
  [
    SingleCall("yield.discover") { try await yields.discover(on: $0.input("network"), limit: 10) },
    SingleCall("yield.getValidators") { try await ["validators": yields.validators(of: $0.input("yield"))] },
    GetYieldPositions(yields: yields),
    SubmitYield(id: "yield.deposit", title: "Deposit and submit", transactions: transactions) {
      try await yields.deposit($0.input("amount"), into: $0.input("yield"))
    },
    SubmitYield(id: "yield.withdraw", title: "Withdraw and submit", transactions: transactions) {
      try await yields.withdraw($0.input("amount"), from: $0.input("yield"))
    },
    ChangeYield(id: "yield.enter", yields: yields, transactions: transactions) {
      try await yields.enter($0.input("yield"), amount: $0.input("amount"), chainID: $0.input("network"))
    },
    ChangeYield(id: "yield.exit", yields: yields, transactions: transactions) {
      try await yields.exit($0.input("yield"), amount: $0.input("amount"), chainID: $0.input("network"))
    },
    ManageYield(yields: yields, transactions: transactions)
  ]
}

/// What the wallet earns on, what it did so far, and the details of the last transaction.
struct GetYieldPositions: UseCase {
  let id = "yield.getPositions"
  let yields: YieldCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let positions = try await run.step("Read the positions") { try await yields.positions(on: network) }
    let history = try await run.step("Read the history") { try await yields.history(on: network) }
    var result: [String: Any] = ["positions": positions, "history": history]
    if let latest = history.first?.transactions.first {
      result["latest"] = try await run.step("Look up the latest transaction") { try await yields.transaction(latest.id) }
    }
    return UseCaseOutput(result)
  }
}

/// A deposit or a withdrawal in one call. The SDK signs, sends and waits.
struct SubmitYield: UseCase {
  let id: String
  let title: String
  let transactions: TransactionCalls
  let submit: (RunContext) async throws -> SubmittedYield

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let submitted = try await run.step(title) { try await submit(run) }
    var result = try await submitted.sent.result(run, transactions, network)
    result["status"] = submitted.status.rawValue
    result["yield"] = submitted.yieldID
    return UseCaseOutput(result)
  }
}

/// The same in small steps: Yield.xyz writes the transactions, and the app sends one after the other.
struct ChangeYield: UseCase {
  let id: String
  let yields: YieldCalls
  let transactions: TransactionCalls
  let build: (RunContext) async throws -> [YieldXyzActionTransaction]

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let built = try await run.step("Build the transactions") { try await build(run) }
    return try await UseCaseOutput(yields.send(built, run, transactions, network))
  }
}

/// Does the first thing that a position offers, like claiming its rewards. Most yields offer
/// nothing, and then there is nothing to test.
struct ManageYield: UseCase {
  let id = "yield.manage"
  let yields: YieldCalls
  let transactions: TransactionCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let positions = try await run.step("Find an action") { try await yields.positions(on: network) }
    let offers = positions.flatMap { position in position.balances.flatMap(\.pendingActions).map { (position.yieldId, $0) } }
    guard let (yieldID, action) = offers.first else { return UseCaseOutput(["actions": [String]()]) }

    let built = try await run.step("Build the transactions") { try await yields.manage(action, of: yieldID, chainID: network) }
    var result = try await yields.send(built, run, transactions, network)
    result["actions"] = offers.map { "\($0.1.type.rawValue) on \($0.0)" }
    return UseCaseOutput(result)
  }
}

private extension YieldCalls {
  /// Sends them in order, because each one needs the one before it to be in a block.
  @MainActor
  func send(
    _ built: [YieldXyzActionTransaction], _ run: RunContext, _ transactions: TransactionCalls, _ network: String
  ) async throws -> [String: Any] {
    var hashes: [String] = []
    for transaction in built {
      let hash = try await run.step(transaction.title) {
        let hash = try await send(transaction, chainID: network)
        try await transactions.waitForSuccess(of: hash, chainID: network)
        return hash
      }
      hashes.append(hash)
    }
    let outcome = hashes.isEmpty ? TransactionOutcome.failed : .success
    return ["txHash": hashes.last ?? "", "outcome": outcome.rawValue, "allHashes": hashes]
  }
}
