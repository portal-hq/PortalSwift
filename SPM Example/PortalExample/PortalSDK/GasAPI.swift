//
//  GasAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Sending from a smart account, where Portal can pay the gas. `sponsorGas` decides for one call.
/// Without it, the setting of your Portal account decides.
struct GasAPI: GasCalls {
  let connection: PortalConnection

  func sendAsset(_ transfer: Transfer, sponsorGas: Bool?) async throws -> String {
    let portal = try await connection.portal()

    // docs:start sponsor-gas-send-asset
    let params = SendAssetParams(to: transfer.to, amount: transfer.amount, token: transfer.token, sponsorGas: sponsorGas)
    let response = try await portal.sendAsset(chainId: transfer.chainID, params: params)
    // docs:end sponsor-gas-send-asset

    return response.txHash
  }

  /// The same transfer with `eth_sendTransaction`.
  func sendTransaction(_ transfer: Transfer, sponsorGas: Bool?) async throws -> String {
    let portal = try await connection.portal()

    // docs:start sponsor-gas-request
    let params = BuildTransactionParam(to: transfer.to, token: transfer.token, amount: transfer.amount)
    let built = try await portal.buildEip155Transaction(chainId: transfer.chainID, params: params)
    let response = try await portal.request(
      chainId: transfer.chainID, method: .eth_sendTransaction, params: [built.transaction], options: RequestOptions(sponsorGas: sponsorGas)
    )
    guard let hash = response.result as? String else { throw TransactionError.noHash }
    // docs:end sponsor-gas-request

    return hash
  }

  /// The wallet's native coin in its smallest unit.
  func balance(on chainID: String) async throws -> Decimal {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }
    let response = try await portal.request(chainId: chainID, method: .eth_getBalance, params: [address, "latest"])
    guard let hex = NodeAnswer(response.result).value as? String, hex.hasPrefix("0x") else { throw ProviderError.noAnswer }
    return number(hex)
  }

  /// The most that the wallet pays for sending the native coin, in its smallest unit. The price of gas
  /// changes all the time, so this is half as much again as it costs now. Portal pays for a smart
  /// account, or declines the transfer.
  func transferFee(on chainID: String) async throws -> Decimal {
    let portal = try await connection.portal()
    if try await portal.client?.isAccountAbstracted == true { return 0 }
    let response = try await portal.request(chainId: chainID, method: .eth_gasPrice, params: [])
    guard let hex = NodeAnswer(response.result).value as? String, hex.hasPrefix("0x") else { throw ProviderError.noAnswer }
    // On a quiet network the node asks for next to nothing, and the transfer still pays 1 gwei.
    return max(number(hex), 1_000_000_000) * 21_000 * 1.5
  }

  private func number(_ hex: String) -> Decimal {
    hex.dropFirst(2).reduce(0) { $0 * 16 + Decimal($1.hexDigitValue ?? 0) }
  }
}

struct Transfer {
  let amount: String
  let token: String
  let to: String
  let chainID: String
}

protocol GasCalls {
  func sendAsset(_ transfer: Transfer, sponsorGas: Bool?) async throws -> String
  func sendTransaction(_ transfer: Transfer, sponsorGas: Bool?) async throws -> String
  func balance(on chainID: String) async throws -> Decimal
  func transferFee(on chainID: String) async throws -> Decimal
}

extension GasCalls {
  /// The balance after a transfer. A node can be a moment behind the one that answered first.
  func balance(on chainID: String, after before: Decimal) async throws -> Decimal {
    var balance = try await balance(on: chainID)
    while balance == before {
      try await Task.sleep(nanoseconds: 1_000_000_000)
      balance = try await self.balance(on: chainID)
    }
    return balance
  }
}
