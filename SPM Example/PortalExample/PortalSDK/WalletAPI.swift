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
      recoveryMethods: portal.availableRecoveryMethods().map(\.title),
      addresses: portal.client?.metadata.namespaces.addresses.reduce(into: [:]) { $0[$1.id] = $1.value } ?? [:]
    )
    // docs:end wallet-state
  }

  /// The parts of the wallet's keys that sign, one for each kind of key. Only their status is here,
  /// never the shares.
  func signingShares() async throws -> [FetchedSharePair] {
    let portal = try await connection.portal()

    // docs:start get-signing-shares
    let shares = try await portal.getSigningShares()
    // docs:end get-signing-shares

    return shares
  }

  func backupShares() async throws -> [FetchedSharePair] {
    let portal = try await connection.portal()

    // docs:start get-backup-shares
    let shares = try await portal.getBackupShares()
    // docs:end get-backup-shares

    return shares
  }

  /// What the wallet can do on each network, for example let someone else pay the gas.
  func capabilities() async throws -> WalletCapabilitiesResponse {
    let portal = try await connection.portal()

    // docs:start get-wallet-capabilities
    let capabilities = try await portal.getWalletCapabilities()
    // docs:end get-wallet-capabilities

    return capabilities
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
  /// By the kind of network.
  let addresses: [String: String]
}

/// The wallet calls the use cases need.
protocol WalletCalls {
  func createWallet() async throws -> CreatedWallet
  func createSolanaWallet() async throws -> String
  func walletReport() async throws -> WalletReport
  func signingShares() async throws -> [FetchedSharePair]
  func backupShares() async throws -> [FetchedSharePair]
  func capabilities() async throws -> WalletCapabilitiesResponse
  func deleteFromDevice() async throws
}
