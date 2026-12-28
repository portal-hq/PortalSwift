//
//  EjectAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Takes the private keys out of Portal, for a user who wants to leave. It puts the whole key on this
/// device, and it can't be undone.
struct EjectAPI: EjectCalls {
  let connection: PortalConnection

  func ejectEthereum(with method: BackupMethods, password: String?, shares: EjectShares) async throws -> String {
    let portal = try await connection.portal()

    // docs:start eject-ethereum
    if let password {
      try portal.setPassword(password)
    }
    let privateKey = try await portal.eject(method, withCipherText: shares.cipherText, andOrganizationBackupShare: shares.ethereum)
    // docs:end eject-ethereum

    return privateKey
  }

  func ejectAll(with method: BackupMethods, password: String?, shares: EjectShares) async throws -> EjectedKeys {
    let portal = try await connection.portal()

    // docs:start eject-all
    if let password {
      try portal.setPassword(password)
    }
    let privateKeys = try await portal.ejectPrivateKeys(
      method, withCipherText: shares.cipherText,
      andOrganizationBackupShare: shares.ethereum, andOrganizationSolanaBackupShare: shares.solana
    )
    // docs:end eject-all

    return EjectedKeys(ethereum: privateKeys[.eip155], solana: privateKeys[.solana])
  }
}

/// What your server adds to an eject with self-managed backups. All of it is `nil` when Portal keeps
/// the backups.
struct EjectShares: Equatable {
  var cipherText: String?
  /// Your organization's share of each wallet.
  var ethereum: String?
  var solana: String?
}

struct EjectedKeys {
  /// Hex.
  let ethereum: String?
  /// Base58.
  let solana: String?
}

/// The eject calls the use cases need.
protocol EjectCalls {
  func ejectEthereum(with method: BackupMethods, password: String?, shares: EjectShares) async throws -> String
  func ejectAll(with method: BackupMethods, password: String?, shares: EjectShares) async throws -> EjectedKeys
}
