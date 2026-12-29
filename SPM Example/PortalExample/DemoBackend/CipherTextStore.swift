//
//  CipherTextStore.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Keeps the cipher text of a backup. The client's environment decides who does it: Portal, or
/// your own server, which is the demo backend here.
struct CipherTextStore: CipherTextStoring {
  /// The signed-in user, as the demo backend knows them.
  struct Account {
    /// `nil` for a user who signed in with Portal and isn't registered there.
    let exchangeUserID: String?
    let backupMode: BackupMode
    let backend: DemoBackendClient

    func userID() throws -> String {
      guard let exchangeUserID else { throw UnknownToDemoBackend() }
      return exchangeUserID
    }
  }

  let account: () async throws -> Account

  /// Where the cipher text goes. Ask before the backup starts, so it never ends with nowhere to
  /// keep its cipher text.
  func place(for client: ClientResponse) async throws -> BackupShareStorage {
    let account = try await account()
    return try resolveBackupShareStorage(
      exchangeUserId: account.exchangeUserID,
      isBackupWithPortalEnabled: client.environment?.backupWithPortalEnabled ?? false,
      isBuiltWithBackupWithPortal: account.backupMode == .portalManaged
    )
  }

  func store(_ backup: PortalBackupWalletResult, of method: BackupMethods) async throws {
    let account = try await account()
    try await storeCipherTextAtCustodian(
      backup.cipherText, backupMethod: method, backupSharePairIds: backup.backupSharePairIds,
      exchangeUserId: account.userID(), backend: account.backend
    )
  }

  /// The cipher text of the active backup.
  func cipherText(of method: BackupMethods, for client: ClientResponse) async throws -> String? {
    try await fetchCipherTextFromCustodian(
      storage: place(for: client), backupMethod: method, client: client, backend: account().backend
    )
  }
}

struct UnknownToDemoBackend: LocalizedError {
  var errorDescription: String? { "The demo backend doesn't know this user" }
}

/// What the backup use cases need to keep a cipher text. Tests replace it with a fake.
protocol CipherTextStoring {
  func place(for client: ClientResponse) async throws -> BackupShareStorage
  func store(_ backup: PortalBackupWalletResult, of method: BackupMethods) async throws
  func cipherText(of method: BackupMethods, for client: ClientResponse) async throws -> String?
}
