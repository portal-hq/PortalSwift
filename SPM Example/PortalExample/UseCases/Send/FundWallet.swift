//
//  FundWallet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Asks the faucet for a little of everything the tests spend, and waits until it has arrived.
struct FundWallet: UseCase {
  let id = "send.fundWallet"
  let assets: AssetCalls
  let transactions: TransactionCalls

  struct Asset: Decodable {
    let network: String
    let token: String
    let amount: String
  }

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let wanted = try JSONDecoder().decode([Asset].self, from: Data(run.input("assets").utf8))
    var received: [[String: String]] = []
    try await run.each(wanted.map { asset in
      ("\(asset.amount) \(asset.token) on \(asset.network)", {
        let hash = try await assets.receiveTestnet(asset.amount, of: asset.token, chainID: asset.network).data?.txHash ?? ""
        let outcome = try await transactions.outcome(of: hash, chainID: asset.network)
        received.append(["network": asset.network, "token": asset.token, "txHash": hash, "outcome": outcome.rawValue])
      })
    })
    return UseCaseOutput(["received": received])
  }
}
