//
//  SendEVMTransaction.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

/// Sends a transaction in two steps: Portal writes it, then `eth_sendTransaction` signs and sends it.
struct SendEVMTransaction: UseCase {
  let id = "send.evmTransaction"
  let transactions: TransactionCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network"), recipient = try run.input("to")
    let amount = try run.input("amount"), token = try run.input("token")

    let built = try await run.step("Build the transaction") {
      try await transactions.buildEVM(amount, of: token, to: recipient, chainID: network)
    }
    let hash = try await run.step("Sign and send") {
      try await transactions.send(built.transaction, chainID: network)
    }
    let outcome = try await run.step("Wait for the network") {
      try await transactions.outcome(of: hash, chainID: network)
    }
    return UseCaseOutput(["txHash": hash, "outcome": outcome.rawValue, "chainId": network])
  }
}
