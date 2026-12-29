//
//  AccountTypeUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

func accountTypeUseCases(accounts: AccountTypeCalls, transactions: TransactionCalls) -> [UseCase] {
  [
    SingleCall("accountType.getStatus") { try await accounts.status(on: $0.input("network")) },
    SingleCall("accountType.getAddresses") { try await accounts.addresses(on: $0.input("network")) },
    UpgradeTo7702(accounts: accounts, transactions: transactions)
  ]
}

/// Upgrades the wallet, then asks what it is now. The SDK returns as soon as the transaction is sent.
struct UpgradeTo7702: UseCase {
  let id = "accountType.upgradeTo7702"
  let accounts: AccountTypeCalls
  let transactions: TransactionCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let hash = try await run.step("Sign the upgrade") { try await accounts.upgradeTo7702(on: network) }
    let outcome = try await run.step("Wait for the network") { try await transactions.outcome(of: hash, chainID: network) }
    let account = try await run.step("Read the account type") { try await accounts.status(on: network) }
    await accounts.refreshAddresses()
    return UseCaseOutput([
      "txHash": hash, "outcome": outcome.rawValue, "status": account.data.status, "eoaAddress": account.metadata.eoaAddress
    ])
  }
}
