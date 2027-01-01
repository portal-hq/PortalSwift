//
//  AccountTypeAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// What kind of account the wallet is on an EVM network: a normal one, a smart one, or a normal one
/// that was upgraded with EIP-7702.
struct AccountTypeAPI: AccountTypeCalls {
  let connection: PortalConnection

  func status(on chainID: String) async throws -> EvmAccountTypeResponse {
    let portal = try await connection.portal()

    // docs:start account-type-status
    let response = try await portal.evmAccountType.getStatus(chainId: chainID)
    // docs:end account-type-status

    return response
  }

  /// The address of the owner's key, and of the smart account if there is one.
  func addresses(on chainID: String) async throws -> EvmAccountTypeAddresses {
    let portal = try await connection.portal()

    // docs:start account-type-addresses
    let addresses = try await portal.evmAccountType.getAddresses(chainId: chainID)
    // docs:end account-type-addresses

    return addresses
  }

  /// Turns the owner's own address into a smart account, and returns the hash of the transaction that
  /// does it. Portal pays for it.
  func upgradeTo7702(on chainID: String) async throws -> String {
    let portal = try await connection.portal()

    // docs:start upgrade-to-7702
    let hash = try await portal.evmAccountType.upgradeTo7702(chainId: chainID)
    // docs:end upgrade-to-7702

    return hash
  }

  /// The upgrade gives the wallet another address, so the app reads its addresses again.
  func refreshAddresses() async { await connection.refreshWallet() }
}

protocol AccountTypeCalls {
  func status(on chainID: String) async throws -> EvmAccountTypeResponse
  func addresses(on chainID: String) async throws -> EvmAccountTypeAddresses
  func upgradeTo7702(on chainID: String) async throws -> String
  func refreshAddresses() async
}
