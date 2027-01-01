//
//  Failures.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import AuthenticationServices
import PortalSwift

/// One call that has to fail with one error.
struct FailingCall: UseCase {
  let id: String
  let step: String
  let isRight: @Sendable (Error) -> Bool
  let call: @Sendable () async throws -> Void

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    try await UseCaseOutput(run.mustFail(step, with: isRight, call))
  }

  static func all(_ portals: SeparatePortalCalls, _ backups: BackupCalls) -> [UseCase] {
    [
      FailingCall(id: "qa.failures.badApiKey", step: "Ask with a made-up key") {
        $0 as? PortalRequestsError == .unauthorized
      } call: {
        try await portals.askWithMadeUpKey()
      },
      FailingCall(id: "qa.failures.offline", step: "Ask at an address that doesn't exist") {
        ($0 as NSError).domain == NSURLErrorDomain
      } call: {
        try await portals.askWithoutNetwork()
      },
      FailingCall(id: "qa.failures.promptCancelled", step: "Close the passkey prompt") {
        ($0 as? ASAuthorizationError)?.code == .canceled
      } call: {
        _ = try await backups.backUp(with: .Passkey, password: nil)
      }
    ]
  }
}

/// Recovers a password backup with another password. The wallet must stay as it was.
struct WrongPassword: UseCase {
  let id = "qa.failures.wrongPassword"
  let backups: BackupCalls
  let cipherTexts: CipherTextStoring
  let wallet: WalletCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let client = try await backups.client()
    var cipherText: String?
    if try await cipherTexts.place(for: client) != .portal {
      cipherText = try await run.step("Get the cipher text") {
        try await cipherTexts.cipherText(of: .Password, for: client)
      }
    }
    let failure = try await run.mustFail("Recover with the wrong password", with: isRight) {
      _ = try await backups.recover(with: .Password, password: "not the password", cipherText: cipherText)
    }
    let after = try await run.step("Look at the wallet") { try await wallet.walletReport() }
    return UseCaseOutput(Report(
      error: failure.error, message: failure.message, onDevice: after.onDevice,
      ethereum: after.addresses["eip155"] ?? "", expectedEthereum: client.metadata.namespaces.eip155?.address ?? ""
    ))
  }

  private func isRight(_ error: Error) -> Bool { (error as? PortalMpcError)?.id == "DECRYPT_FAILED" }

  private struct Report {
    let error: String
    let message: String
    let onDevice: Bool
    let ethereum: String
    let expectedEthereum: String
  }
}

/// Starts two backups at the same moment. One must be refused, and the other must finish.
struct WalletChangeInProgress: UseCase {
  let id = "qa.failures.walletChangeInProgress"
  let backups: BackupCalls
  let cipherTexts: CipherTextStoring

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let password = try run.input("password")
    let place = try await cipherTexts.place(for: backups.client())

    let (backup, refusal) = try await run.step("Start two backups at once") {
      async let one = attempt(password)
      async let two = attempt(password)
      return try await outcome(of: [one, two])
    }
    let isActive = try await run.finish(backup, of: .Password, keptBy: place, backups, cipherTexts)
    return UseCaseOutput(Report(error: refusal.error, message: refusal.message, active: isActive))
  }

  private func attempt(_ password: String) async -> Swift.Result<PortalBackupWalletResult, Error> {
    do { return try await .success(backups.backUp(with: .Password, password: password)) } catch { return .failure(error) }
  }

  /// Which of the two starts first is up to chance.
  private func outcome(of attempts: [Swift.Result<PortalBackupWalletResult, Error>]) throws -> (PortalBackupWalletResult, ExpectedFailure) {
    var backups: [PortalBackupWalletResult] = []
    var refusals: [ExpectedFailure] = []
    for attempt in attempts {
      switch attempt {
      case let .success(backup): backups.append(backup)
      case let .failure(error) where error as? MpcError == .walletModificationAlreadyInProgress: refusals.append(ExpectedFailure(error))
      case let .failure(error): throw error
      }
    }
    guard let backup = backups.first, let refusal = refusals.first else { throw DidNotFail() }
    return (backup, refusal)
  }

  private struct Report {
    let error: String
    let message: String
    let active: Bool
  }
}
