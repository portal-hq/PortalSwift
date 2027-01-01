//
//  EjectKeys.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Takes the private keys out of Portal, and proves that they are the wallet's.
struct EjectKeys: UseCase {
  enum Scope { case ethereum, all }

  let id: String
  let method: BackupMethods
  let scope: Scope
  let backups: BackupCalls
  let ejects: EjectCalls
  let server: EjectPermitting
  let signing: SigningCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let password = try run.password(for: method)
    let client = try await backups.client()
    // The key of a smart account is its owner's, and that has an address of its own.
    let expectedEthereum = try await signing.signingAddress(chainID: "eip155:11155111")

    let shares = try await run.step("Ask your server to allow it") {
      try await server.prepareEject(with: method, of: scope == .all ? [.SECP256K1, .ED25519] : [.SECP256K1], for: client)
    }
    let keys = try await run.step("Eject the keys") { () -> EjectedKeys in
      switch scope {
      case .all: return try await ejects.ejectAll(with: method, password: password, shares: shares)
      case .ethereum: return try await EjectedKeys(ethereum: ejects.ejectEthereum(with: method, password: password, shares: shares), solana: nil)
      }
    }
    // Only the public key of each one is used from here on.
    let ethereumAddress = try await run.step("Work out whose keys they are") {
      try await keys.ethereum.map(PublicKey.ofEthereum).asyncMap(signing.address(ofPublicKey:))
    }
    return try UseCaseOutput(Report(
      ethereumAddress: ethereumAddress,
      solanaAddress: keys.solana.map(PublicKey.ofSolana),
      expectedEthereum: expectedEthereum,
      expectedSolana: client.metadata.namespaces.solana?.address ?? "",
      keys: [("Ethereum", keys.ethereum), ("Solana", keys.solana)].compactMap { name, key in
        key.map { EjectedKey(chain: name, privateKey: $0) }
      }
    ))
  }

  private struct Report {
    let ethereumAddress: String?
    let solanaAddress: String?
    let expectedEthereum: String
    let expectedSolana: String
    let keys: [EjectedKey]
  }
}

/// One key in the result of an eject. The app hides every field with this name.
struct EjectedKey: Decodable, Equatable {
  let chain: String
  let privateKey: String
}

extension Optional {
  func asyncMap<Value>(_ change: (Wrapped) async throws -> Value) async rethrows -> Value? {
    guard let self else { return nil }
    return try await change(self)
  }
}
