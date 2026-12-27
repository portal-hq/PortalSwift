//
//  AssetsAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// What the wallet holds, and the faucet that puts test money in it.
struct AssetsAPI: AssetCalls {
  let connection: PortalConnection

  /// The native coin, the tokens and the NFTs on one network.
  func assets(on chainID: String) async throws -> NetworkAssets {
    let portal = try await connection.portal()

    // docs:start get-assets
    let assets = try await portal.getAssets(chainID)
    // docs:end get-assets

    return NetworkAssets(assets)
  }

  /// Asks Portal's faucet for test money. Each token has a limit per day.
  func receiveTestnet(_ amount: String, of token: String, chainID: String) async throws -> FundResponse {
    let portal = try await connection.portal()

    // docs:start receive-testnet-asset
    let response = try await portal.receiveTestnetAsset(chainId: chainID, params: FundParams(amount: amount, token: token))
    // The faucet can refuse without throwing, for example when the daily limit is reached.
    guard response.data != nil else {
      throw FaucetError.refused(response.error?.message ?? "It gave no reason")
    }
    // docs:end receive-testnet-asset

    return response
  }
}

enum FaucetError: LocalizedError {
  case refused(String)

  var errorDescription: String? {
    switch self {
    case let .refused(reason): return "The faucet sent nothing: \(reason)"
    }
  }
}

struct NetworkAssets: Equatable {
  struct Token: Equatable {
    let symbol: String
    let amount: String
  }

  /// The native coin first.
  let tokens: [Token]
  let nftCount: Int
}

extension NetworkAssets {
  init(_ response: AssetsResponse) {
    let native = response.nativeBalance.map { Token(symbol: $0.symbol ?? "Native coin", amount: $0.balance ?? "0") }
    let others = (response.tokenBalances ?? []).map { Token(symbol: $0.symbol ?? $0.name ?? "Token", amount: $0.balance ?? "0") }
    tokens = [native].compactMap { $0 } + others
    nftCount = response.nfts?.count ?? 0
  }
}

/// The asset calls the app needs.
protocol AssetCalls: Sendable {
  func assets(on chainID: String) async throws -> NetworkAssets
  func receiveTestnet(_ amount: String, of token: String, chainID: String) async throws -> FundResponse
}
