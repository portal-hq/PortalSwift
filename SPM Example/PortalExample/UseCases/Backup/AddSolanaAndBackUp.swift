//
//  AddSolanaAndBackUp.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Gives a user who has only an Ethereum wallet a Solana one, and backs both up.
struct AddSolanaAndBackUp: UseCase {
  let id = "backup.solanaAndBackup"
  let backups: BackupCalls
  let cipherTexts: CipherTextStoring

  /// By the names the catalog lists, which both apps share.
  private static let methods: [String: BackupMethods] = [
    "Password": .Password, "Google Drive": .GoogleDrive, "Passkey": .Passkey, "Firebase": .Firebase
  ]

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let name = try run.input("method")
    guard let method = Self.methods[name] else { throw UnknownBackupMethod(name: name) }
    let password = try run.password(for: method)
    let place = try await cipherTexts.place(for: backups.client())

    let (solana, backup) = try await run.step("Create the Solana wallet and back up") {
      try await backups.addSolanaAndBackUp(with: method, password: password)
    }
    let isActive = try await run.finish(backup, of: method, keptBy: place, backups, cipherTexts)
    return UseCaseOutput(Report(solana: solana, method: method.title, active: isActive))
  }

  private struct Report {
    let solana: String
    let method: String
    let active: Bool
  }
}

struct UnknownBackupMethod: LocalizedError {
  let name: String
  var errorDescription: String? { "\(name) isn't a backup method of this use case" }
}
