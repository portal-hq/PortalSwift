//
//  DeleteKeychain.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct DeleteKeychain: UseCase {
  let id = "wallet.deleteKeychain"
  let wallet: WalletCalls

  func run(_: RunContext) async throws -> UseCaseOutput {
    try await wallet.deleteFromDevice()
    return try await UseCaseOutput(wallet.walletReport())
  }
}
