//
//  BackupAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Backing the wallet up, and recovering it. It is the same for every method.
struct BackupAPI: BackupCalls {
  let connection: PortalConnection

  /// Encrypts the backup share. The key goes where the method says, like the user's iCloud. Only a
  /// password backup takes a password. The backup isn't complete until `complete` runs.
  func backUp(with method: BackupMethods, password: String?) async throws -> PortalBackupWalletResult {
    let portal = try await connection.portal()

    // docs:start back-up
    if let password {
      try portal.setPassword(password)
    }
    let backup = try await portal.backupWalletWithResult(method)
    // docs:end back-up

    return backup
  }

  /// Tells Portal that the cipher text is stored, then asks if this backup is now the active one.
  /// When Portal keeps the cipher text, the backup is already complete and this only asks.
  func complete(_ backup: PortalBackupWalletResult) async throws -> Bool {
    let portal = try await connection.portal()

    // docs:start complete-backup
    try await backup.storageCallback()
    let client = try await portal.api.getClient()
    let completed = client.wallets.flatMap(\.backupSharePairs).filter { $0.status == .completed }.map(\.id)
    // docs:end complete-backup

    await connection.refreshWallet()
    return !backup.backupSharePairIds.isEmpty && Set(backup.backupSharePairIds).isSubset(of: completed)
  }

  /// Brings the wallet back to this device. `cipherText` is `nil` when Portal keeps it.
  func recover(with method: BackupMethods, password: String?, cipherText: String?) async throws -> RecoveredWallet {
    let portal = try await connection.portal()

    // docs:start recover
    if let password {
      try portal.setPassword(password)
    }
    let addresses = try await portal.recoverWallet(method, withCipherText: cipherText)
    let isOnDevice = try await portal.isWalletOnDevice()
    // docs:end recover

    await connection.refreshWallet()
    return RecoveredWallet(ethereum: addresses.ethereum, solana: addresses.solana, onDevice: isOnDevice)
  }

  /// For a user from before Portal had Solana: adds the Solana wallet, and backs both wallets up.
  func addSolanaAndBackUp(with method: BackupMethods, password: String?) async throws -> (solana: String, backup: PortalBackupWalletResult) {
    let portal = try await connection.portal()

    // docs:start add-solana-and-back-up
    if let password {
      try portal.setPassword(password)
    }
    let result = try await portal.generateSolanaWalletAndBackupShares(method)
    // docs:end add-solana-and-back-up

    // This call doesn't say which backup shares it made, so they are read from the client.
    let shares = try await portal.api.getClient().wallets.flatMap(\.backupSharePairs).filter { $0.backupMethod == method }
    return (result.solanaAddress, PortalBackupWalletResult(
      cipherText: result.cipherText, backupSharePairIds: shares.map(\.id), storageCallback: result.storageCallback
    ))
  }

  /// The user's client as Portal has it right now. It says which backup is the active one.
  func client() async throws -> ClientResponse {
    try await connection.portal().api.getClient()
  }
}

struct RecoveredWallet {
  let ethereum: String
  let solana: String?
  let onDevice: Bool
}

/// The backup calls the use cases need.
protocol BackupCalls {
  func backUp(with method: BackupMethods, password: String?) async throws -> PortalBackupWalletResult
  func complete(_ backup: PortalBackupWalletResult) async throws -> Bool
  func recover(with method: BackupMethods, password: String?, cipherText: String?) async throws -> RecoveredWallet
  func addSolanaAndBackUp(with method: BackupMethods, password: String?) async throws -> (solana: String, backup: PortalBackupWalletResult)
  func client() async throws -> ClientResponse
}
