//
//  EjectPermission.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// An eject needs your server's help, so that no app can do it alone.
extension CipherTextStore: EjectPermitting {
  /// With Portal-managed backups the server allows the eject for a short time. With self-managed ones
  /// it hands over the cipher text and the organization's shares.
  func prepareEject(with method: BackupMethods, of curves: [PortalCurve], for client: ClientResponse) async throws -> EjectShares {
    let account = try await account()
    guard try await place(for: client) != .portal else {
      for curve in curves {
        try await allowEject(of: wallet(on: curve, backedUpWith: method, in: client), account)
      }
      return EjectShares()
    }

    func share(on curve: PortalCurve) async throws -> String? {
      guard curves.contains(curve) else { return nil }
      return try await fetchOrganizationShareFromCustodian(
        exchangeUserId: account.exchangeUserID, backupMethod: method, curve: curve, client: client, backend: account.backend
      )
    }
    return try await EjectShares(
      cipherText: cipherText(of: method, for: client), ethereum: share(on: .SECP256K1), solana: share(on: .ED25519)
    )
  }

  private func allowEject(of walletID: String, _ account: Account) async throws {
    let _: String = try await account.backend.post("/mobile/\(account.exchangeUserID)/prepare-eject", ["walletId": walletID])
  }

  /// Only a wallet with a completed backup can be ejected.
  private func wallet(on curve: PortalCurve, backedUpWith method: BackupMethods, in client: ClientResponse) throws -> String {
    let wallet = client.wallets.first { wallet in
      wallet.curve == curve && wallet.backupSharePairs.contains { $0.status == .completed && $0.backupMethod == method }
    }
    guard let wallet else { throw NoBackup(method: method.title) }
    return wallet.id
  }
}

struct NoBackup: LocalizedError {
  let method: String
  var errorDescription: String? { "There is no completed \(method) backup" }
}

/// What the eject use cases need from your server. Tests replace it with a fake.
protocol EjectPermitting {
  func prepareEject(with method: BackupMethods, of curves: [PortalCurve], for client: ClientResponse) async throws -> EjectShares
}
