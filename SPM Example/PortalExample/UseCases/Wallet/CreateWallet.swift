//
//  CreateWallet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct CreateWallet: UseCase {
  let id = "wallet.create"
  let wallet: WalletCalls

  func run(_: RunContext) async throws -> UseCaseOutput {
    try await UseCaseOutput(wallet.createWallet())
  }
}
