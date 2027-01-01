//
//  ReadWalletState.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct ReadWalletState: UseCase {
  let id = "wallet.state"
  let wallet: WalletCalls

  func run(_: RunContext) async throws -> UseCaseOutput {
    try await UseCaseOutput(wallet.walletReport())
  }
}
