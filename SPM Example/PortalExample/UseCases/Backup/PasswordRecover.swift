//
//  PasswordRecover.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct PasswordRecover: UseCase {
  let id = "backup.password.recover"
  let backups: BackupCalls
  let cipherTexts: CipherTextStoring

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let password = try run.input("password")
    let client = try await backups.client()

    var cipherText: String?
    if try await cipherTexts.place(for: client) != .portal {
      cipherText = try await run.step("Get the cipher text") {
        try await cipherTexts.cipherText(of: .Password, for: client)
      }
    }
    let wallet = try await run.step("Recover the wallet") {
      try await backups.recover(password: password, cipherText: cipherText)
    }
    return UseCaseOutput(Report(
      ethereum: wallet.ethereum,
      solana: wallet.solana,
      onDevice: wallet.onDevice,
      expectedEthereum: client.metadata.namespaces.eip155?.address ?? "",
      expectedSolana: client.metadata.namespaces.solana?.address ?? ""
    ))
  }

  private struct Report {
    let ethereum: String
    let solana: String?
    let onDevice: Bool
    let expectedEthereum: String
    let expectedSolana: String
  }
}
