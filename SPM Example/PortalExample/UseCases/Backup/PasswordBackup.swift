//
//  PasswordBackup.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct PasswordBackup: UseCase {
  let id = "backup.password.backup"
  let backups: BackupCalls
  let cipherTexts: CipherTextStoring

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let password = try run.input("password")
    let place = try await cipherTexts.place(for: backups.client())

    let backup = try await run.step("Back up the wallet") {
      try await backups.backUp(password: password)
    }
    if place != .portal {
      try await run.step("Store the cipher text") {
        try await cipherTexts.store(backup, of: .Password)
      }
    }
    let isActive = try await run.step("Confirm the backup") {
      try await backups.complete(backup)
    }
    return UseCaseOutput(Report(
      method: "Password",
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
