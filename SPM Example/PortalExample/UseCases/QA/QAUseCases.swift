//
//  QAUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// What the QA lab needs from the rest of the app.
struct QATools {
  let cipherTexts: CipherTextStoring
  let approvals: SigningApprovals
  let portals: SeparatePortalCalls
  let history: BenchmarkHistory
  /// Everything that changes how long a call takes, as text.
  let settings: () async -> String
  let signUp: () async throws -> UserResult
}

@MainActor
func qaUseCases(_ connection: PortalConnection, _ tools: QATools) -> [UseCase] {
  let signing = SigningAPI(connection: connection)
  let backups = BackupAPI(connection: connection)
  let transactions = TransactionsAPI(connection: connection)
  let assets = AssetsAPI(connection: connection)

  func benchmark(_ name: String, _ prepare: @escaping (RunContext) async throws -> Benchmark.Repeat) -> UseCase {
    Benchmark(id: "qa.benchmark.\(name)", history: tools.history, settings: tools.settings, prepare: prepare)
  }

  return FailingCall.all(tools.portals, backups) + [
    WrongPassword(backups: backups, cipherTexts: tools.cipherTexts, wallet: WalletAPI(connection: connection)),
    WalletChangeInProgress(backups: backups, cipherTexts: tools.cipherTexts),
    ApproveSigning(signing: signing, approvals: tools.approvals),
    RejectSigning(signing: signing, approvals: tools.approvals),
    IdempotencyRejection(transactions: transactions),
    benchmark("personalSign") { run in
      let message = try run.input("message")
      let network = try run.input("network")
      return .init { _ = try await signing.personalSign(message, chainID: network) }
    },
    benchmark("sendAsset") { run in
      let network = try run.input("network")
      let recipient = try run.input("to")
      let amount = try run.input("amount")
      var hash = ""
      return .init {
        hash = try await assets.send(amount, of: "NATIVE", to: recipient, chainID: network).txHash
      } cleanUp: {
        // The next one would use the same place in the wallet's queue.
        try await transactions.waitForSuccess(of: hash, chainID: network)
      }
    },
    benchmark("createWallet") { _ in
      let wallet = try await tools.portals.wallet(for: tools.signUp())
      return .init(work: wallet.create, cleanUp: wallet.delete)
    },
    benchmark("passwordBackup") { run in
      let password = try run.input("password")
      let place = try await tools.cipherTexts.place(for: backups.client())
      return .init {
        let backup = try await backups.backUp(with: .Password, password: password)
        if place != .portal { try await tools.cipherTexts.store(backup, of: .Password) }
        _ = try await backups.complete(backup)
      }
    }
  ]
}
