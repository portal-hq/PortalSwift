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

  /// Everything the wallet holds on one network, as the SDK returns it.
  func allAssets(on chainID: String) async throws -> AssetsResponse {
    try await connection.portal().getAssets(chainID)
  }

  /// The tokens of the wallet with their contracts. `getAssets` has the native coin and names too.
  func balances(on chainID: String) async throws -> [FetchedBalance] {
    let portal = try await connection.portal()

    // docs:start get-balances
    let balances = try await portal.getBalances(chainID)
    // docs:end get-balances

    return balances
  }

  func nfts(on chainID: String) async throws -> [NftAsset] {
    let portal = try await connection.portal()

    // docs:start get-nft-assets
    let nfts = try await portal.getNftAssets(chainID)
    // docs:end get-nft-assets

    return nfts
  }

  /// The wallet's own address on a network.
  func address(on chainID: String) async throws -> String {
    guard let address = try await connection.portal().getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }
    return address
  }

  /// Sends the native coin or a token, on any network Portal supports.
  func send(_ amount: String, of token: String, to recipient: String, chainID: String) async throws -> SentAsset {
    let portal = try await connection.portal()

    // docs:start send-asset
    // One key for each transfer. To retry this exact transfer, use its key again, and Portal refuses
    // to send it twice. Bitcoin has no such keys.
    let key = chainID.hasPrefix("bip122:") ? nil : generateIdempotencyKey()
    let params = SendAssetParams(to: recipient, amount: amount, token: token, idempotencyKey: key)
    let response = try await portal.sendAsset(chainId: chainID, params: params)
    // docs:end send-asset

    return SentAsset(txHash: response.txHash, idempotencyKey: key)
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

struct SentAsset {
  let txHash: String
  let idempotencyKey: String?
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
  func allAssets(on chainID: String) async throws -> AssetsResponse
  func balances(on chainID: String) async throws -> [FetchedBalance]
  func nfts(on chainID: String) async throws -> [NftAsset]
  func address(on chainID: String) async throws -> String
  func send(_ amount: String, of token: String, to recipient: String, chainID: String) async throws -> SentAsset
  func receiveTestnet(_ amount: String, of token: String, chainID: String) async throws -> FundResponse
}
