//
//  CreateSolanaWallet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct CreateSolanaWallet: UseCase {
  let id = "wallet.createSolana"
  let wallet: WalletCalls

  func run(_: RunContext) async throws -> UseCaseOutput {
    try await UseCaseOutput(["solana": wallet.createSolanaWallet()])
  }
}
