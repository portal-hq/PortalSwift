//
//  IdempotencyRejection.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Uses one idempotency key for three sends. Only the first may reach the network: the second is the
/// same transaction again, and the third is a different one.
struct IdempotencyRejection: UseCase {
  let id = "qa.idempotencyRejection"
  let transactions: TransactionCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let recipient = try run.input("to")
    let amount = try run.input("amount")
    let otherAmount = try run.input("otherAmount")
    let key = generateIdempotencyKey()

    let (transaction, other) = try await run.step("Build two transactions") {
      try await (
        transactions.buildEVM(amount, of: "NATIVE", to: recipient, chainID: network).transaction,
        transactions.buildEVM(otherAmount, of: "NATIVE", to: recipient, chainID: network).transaction
      )
    }
    let hash = try await run.step("Send the first one") {
      try await transactions.send(transaction, chainID: network, idempotencyKey: key)
    }
    let repeated = try await rejection("Send it again", of: transaction, network, key, run)
    let different = try await rejection("Send the other one with the same key", of: other, network, key, run)
    return UseCaseOutput(Report(txHash: hash, repeated: repeated, different: different, chainId: network))
  }

  /// The ID of the error that Portal refuses the send with.
  private func rejection(
    _ step: String, of transaction: Eip115Transaction, _ network: String, _ key: String, _ run: RunContext
  ) async throws -> String {
    try await run.step(step) {
      do {
        _ = try await transactions.send(transaction, chainID: network, idempotencyKey: key)
      } catch let error as PortalMpcError {
        guard let id = error.id else { throw error }
        return id
      }
      throw DidNotFail()
    }
  }

  private struct Report {
    let txHash: String
    let repeated: String
    let different: String
    let chainId: String
  }
}
