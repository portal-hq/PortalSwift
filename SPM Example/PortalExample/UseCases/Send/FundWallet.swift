//
//  FundWallet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Asks the faucet for a little of everything the tests spend, and waits until it has arrived.
struct FundWallet: UseCase {
  let id: String
  let assets: AssetCalls
  let transactions: TransactionCalls
  let memory: FaucetMemory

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
        try await memory.keep(.init(
          wallet: assets.address(on: asset.network), network: asset.network, token: asset.token, amount: asset.amount, txHash: hash
        ))
        try await transactions.waitForSuccess(of: hash, chainID: asset.network)
        received.append(["network": asset.network, "token": asset.token, "txHash": hash])
      })
    })
    return UseCaseOutput(["received": received])
  }
}
