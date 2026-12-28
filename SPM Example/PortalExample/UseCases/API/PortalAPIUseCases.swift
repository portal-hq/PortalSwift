//
//  PortalAPIUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// The reads of Portal's API. Each one is a single call.
func portalAPIUseCases(assets: AssetCalls, transactions: TransactionCalls, wallet: WalletCalls) -> [UseCase] {
  func assetsOn(_ run: RunContext) async throws -> Any { try await assets.allAssets(on: run.input("network")) }
  func nftsOn(_ run: RunContext) async throws -> Any { try await ["nfts": assets.nfts(on: run.input("network"))] }

  return [
    SingleCall("api.getAssets.evm", assetsOn),
    SingleCall("api.getAssets.solana", assetsOn),
    SingleCall("api.getNftAssets.evm", nftsOn),
    SingleCall("api.getBalances") { try await ["balances": assets.balances(on: $0.input("network"))] },
    SingleCall("api.getTransactions") { try await ["transactions": transactions.history(on: $0.input("network"), limit: 10)] },
    SingleCall("api.getSigningShares") { _ in try await ["shares": wallet.signingShares()] },
    SingleCall("api.getBackupShares") { _ in try await ["shares": wallet.backupShares()] },
    SingleCall("api.getWalletCapabilities") { _ in try await ["networks": wallet.capabilities()] },
    SingleCall("api.simulateTransaction") {
      try await transactions.simulate(value: $0.input("value"), to: $0.input("to"), chainID: $0.input("network"))
    },
    SingleCall("api.evaluateTransaction") {
      try await transactions.evaluate(
        value: $0.input("value"), to: $0.input("to"), operation: $0.input("operation"), chainID: $0.input("network")
      )
    },
    SingleCall("api.buildEip155Transaction") {
      try await transactions.buildEVM($0.input("amount"), of: $0.input("token"), to: $0.input("to"), chainID: $0.input("network"))
    },
    SingleCall("api.buildSolanaTransaction") {
      try await transactions.buildSolana($0.input("amount"), of: $0.input("token"), to: $0.input("to"), chainID: $0.input("network"))
    },
    SingleCall("api.solGetTransaction") {
      try await transactions.solanaTransaction($0.input("signature"), chainID: $0.input("network"))
    }
  ]
}
