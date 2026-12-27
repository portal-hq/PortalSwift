//
//  WalletAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Creating and reading the wallet.
struct WalletAPI: WalletCalls {
  let connection: PortalConnection

  /// Creates the wallet of the signed-in user and returns its addresses.
  func createWallet() async throws -> CreatedWallet {
    let portal = try await connection.portal()

    // docs:start create-wallet
    let addresses = try await portal.createWallet()
    // docs:end create-wallet

    await connection.refreshWallet()
    return CreatedWallet(ethereum: addresses.ethereum, solana: addresses.solana)
  }
}

struct CreatedWallet {
  let ethereum: String
  let solana: String
}

/// The wallet calls the use cases need.
protocol WalletCalls {
  func createWallet() async throws -> CreatedWallet
}
