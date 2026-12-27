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

  /// Adds a Solana wallet to a user who only has an Ethereum one, and returns its address.
  /// `createWallet` makes both, so this is for users of older apps.
  func createSolanaWallet() async throws -> String {
    let portal = try await connection.portal()

    // docs:start create-solana-wallet
    let address = try await portal.createSolanaWallet()
    // docs:end create-solana-wallet

    await connection.refreshWallet()
    return address
  }

  /// Everything the SDK can say about the wallet of the signed-in user.
  func walletReport() async throws -> WalletReport {
    let portal = try await connection.portal()

    // docs:start wallet-state
    return try await WalletReport(
      walletExists: portal.doesWalletExist(),
      onDevice: portal.isWalletOnDevice(),
      backedUp: portal.isWalletBackedUp(),
      recoverable: portal.isWalletRecoverable(),
      recoveryMethods: portal.availableRecoveryMethods().map(\.title)
    )
    // docs:end wallet-state
  }

  /// Removes the wallet from this device. Only a backup brings it back.
  func deleteFromDevice() async throws {
    let portal = try await connection.portal()

    // docs:start delete-shares
    try await portal.deleteShares()
    // docs:end delete-shares

    await connection.refreshWallet()
  }
}

struct CreatedWallet {
  let ethereum: String
  let solana: String
}

struct WalletReport {
  let walletExists: Bool
  let onDevice: Bool
  let backedUp: Bool
  let recoverable: Bool
  let recoveryMethods: [String]
}

/// The wallet calls the use cases need.
protocol WalletCalls {
  func createWallet() async throws -> CreatedWallet
  func createSolanaWallet() async throws -> String
  func walletReport() async throws -> WalletReport
  func deleteFromDevice() async throws
}
