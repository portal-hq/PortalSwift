//
//  BackupAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Backing the wallet up with a password, and recovering it.
struct BackupAPI: BackupCalls {
  let connection: PortalConnection

  /// Encrypts the backup share with the password. The backup isn't complete until `complete` runs.
  func backUp(password: String) async throws -> PortalBackupWalletResult {
    let portal = try await connection.portal()

    // docs:start back-up-with-password
    try portal.setPassword(password)
    let backup = try await portal.backupWalletWithResult(.Password)
    // docs:end back-up-with-password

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
  func recover(password: String, cipherText: String?) async throws -> RecoveredWallet {
    let portal = try await connection.portal()

    // docs:start recover-with-password
    try portal.setPassword(password)
    let addresses = try await portal.recoverWallet(.Password, withCipherText: cipherText)
    let isOnDevice = try await portal.isWalletOnDevice()
    // docs:end recover-with-password

    await connection.refreshWallet()
    return RecoveredWallet(ethereum: addresses.ethereum, solana: addresses.solana, onDevice: isOnDevice)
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
  func backUp(password: String) async throws -> PortalBackupWalletResult
  func complete(_ backup: PortalBackupWalletResult) async throws -> Bool
  func recover(password: String, cipherText: String?) async throws -> RecoveredWallet
  func client() async throws -> ClientResponse
}
