//
//  SponsorMatrix.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Sends the native coin of a smart account six times: with `sendAsset` and with
/// `eth_sendTransaction`, each with sponsorship not set, on and off. No call says who paid the gas,
/// but the balance does: it falls by more than the amount only when the wallet paid.
struct SponsorMatrix: UseCase {
  let id = "gas.sponsorMatrix"
  let gas: GasCalls
  let transactions: TransactionCalls

  private static let options: [(name: String, title: String, sponsorGas: Bool?)] = [
    ("notSet", "sponsorship not set", nil), ("on", "sponsored", true), ("off", "not sponsored", false)
  ]

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let transfer = try Transfer(
      amount: run.input("amount"), token: run.input("token"), to: run.input("to"), chainID: run.input("network")
    )
    let ways = [("sendAsset", "sendAsset", gas.sendAsset), ("request", "eth_sendTransaction", gas.sendTransaction)]
    var results: [String: [String: [String: String]]] = [:]

    try await run.each(ways.flatMap { way, title, send in
      Self.options.map { option in
        ("\(title), \(option.title)", {
          results[way, default: [:]][option.name] = try await payer(of: transfer) { try await send(transfer, option.sponsorGas) }
        })
      }
    })
    return UseCaseOutput(results)
  }

  private func payer(of transfer: Transfer, send: () async throws -> String) async throws -> [String: String] {
    let before = try await gas.balance(on: transfer.chainID)
    let hash = try await send()
    try await transactions.waitForSuccess(of: hash, chainID: transfer.chainID)

    // A node can be a moment behind the one that answered first.
    var after = try await gas.balance(on: transfer.chainID)
    while after == before {
      try await Task.sleep(nanoseconds: 1_000_000_000)
      after = try await gas.balance(on: transfer.chainID)
    }
    let coin = Decimal(sign: .plus, exponent: 18, significand: 1)
    let spentOnGas = (before - after) / coin - (Decimal(string: transfer.amount) ?? 0)
    return [
      "txHash": hash, "paidBy": spentOnGas == 0 ? "Portal" : "Wallet", "gas": "\(spentOnGas)"
    ]
  }
}
