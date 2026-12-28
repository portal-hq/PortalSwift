//
//  SendAsset.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

/// Sends an asset with `sendAsset`, and waits until the network has accepted it. The networks differ
/// only in their default inputs, so one type serves them all.
struct SendAsset: UseCase {
  let id: String
  let assets: AssetCalls
  let transactions: TransactionCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network"), recipient = try run.input("to")
    let amount = try run.input("amount"), token = try run.input("token")

    let sent = try await run.step("Sign and send") {
      try await assets.send(amount, of: token, to: recipient, chainID: network)
    }
    let outcome = try await run.step("Wait for the network") {
      try await transactions.outcome(of: sent.txHash, chainID: network)
    }
    return UseCaseOutput([
      "txHash": sent.txHash, "outcome": outcome.rawValue, "chainId": network, "idempotencyKey": sent.idempotencyKey ?? "None"
    ])
  }
}
