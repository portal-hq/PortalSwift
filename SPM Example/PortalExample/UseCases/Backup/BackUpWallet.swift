//
//  BackUpWallet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Backs the wallet up with one method.
struct BackUpWallet: UseCase {
  let id: String
  let method: BackupMethods
  let backups: BackupCalls
  let cipherTexts: CipherTextStoring

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let password = try run.password(for: method)
    let place = try await cipherTexts.place(for: backups.client())

    let backup = try await run.step("Back up the wallet") {
      try await backups.backUp(with: method, password: password)
    }
    let isActive = try await run.finish(backup, of: method, keptBy: place, backups, cipherTexts)
    return UseCaseOutput(Report(
      method: method.title,
      keptBy: place == .portal ? "Portal" : "Demo backend",
      active: isActive,
      backupSharePairIds: backup.backupSharePairIds
    ))
  }

  private struct Report {
    let method: String
    let keptBy: String
    let active: Bool
    let backupSharePairIds: [String]
  }
}

extension RunContext {
  /// Only a password backup has a password. The other methods show a prompt of their own.
  nonisolated func password(for method: BackupMethods) throws -> String? {
    try method == .Password ? input("password") : nil
  }

  /// Stores the cipher text if Portal doesn't, then confirms the backup.
  func finish(
    _ backup: PortalBackupWalletResult, of method: BackupMethods, keptBy place: BackupShareStorage,
    _ backups: BackupCalls, _ cipherTexts: CipherTextStoring
  ) async throws -> Bool {
    if place != .portal {
      try await step("Store the cipher text") { try await cipherTexts.store(backup, of: method) }
    }
    return try await step("Confirm the backup") { try await backups.complete(backup) }
  }
}
