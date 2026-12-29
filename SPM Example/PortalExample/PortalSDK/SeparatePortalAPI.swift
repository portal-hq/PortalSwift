//
//  SeparatePortalAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Calls made with a `Portal` object of their own. The one of the signed-in user isn't touched.
struct SeparatePortalAPI: SeparatePortalCalls {
  let hosts: () async -> PortalHosts

  /// Asks for the client with a key that nobody has.
  func askWithMadeUpKey() async throws {
    let hosts = await hosts()

    // docs:start bad-api-key
    let portal = try Portal("made-up-key", apiHost: hosts.api, mpcHost: hosts.mpc)
    _ = try await portal.api.getClient()
    // docs:end bad-api-key
  }

  /// Asks for the client at an address that doesn't exist, which is how a phone without a network
  /// sees every address.
  func askWithoutNetwork() async throws {
    let portal = try Portal("made-up-key", apiHost: "offline.invalid", mpcHost: "offline.invalid")
    _ = try await portal.api.getClient()
  }

  func wallet(for user: UserResult) async throws -> NewWallet {
    let hosts = await hosts()
    let portal = try Portal(user.clientApiKey, apiHost: hosts.api, mpcHost: hosts.mpc, enclaveMPCHost: hosts.enclave)
    return NewWallet(
      create: { _ = try await portal.createWallet() },
      delete: { try await portal.deleteShares() }
    )
  }
}

/// The wallet of a user who isn't signed in.
struct NewWallet {
  let create: () async throws -> Void
  /// Removes it from this device again.
  let delete: () async throws -> Void
}

/// The calls the QA use cases need. Tests replace it with a fake.
protocol SeparatePortalCalls {
  func askWithMadeUpKey() async throws
  func askWithoutNetwork() async throws
  func wallet(for user: UserResult) async throws -> NewWallet
}
