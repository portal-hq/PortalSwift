//
//  DelegationUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

func delegationUseCases(_ delegations: DelegationCalls, _ transactions: TransactionCalls) -> [UseCase] {
  let perNetwork = ["evm", "solana"].flatMap { family -> [UseCase] in
    [
      SingleCall("delegations.getStatus.\(family)") {
        try await delegations.status(of: $0.input("delegate"), token: $0.input("token"), chainID: $0.input("network"))
      },
      ChangeDelegation(id: "delegations.approve.\(family)", delegations: delegations, transactions: transactions) { run in
        try await send(run, "Build the approval", delegations) {
          try await delegations.approve(run.input("delegate"), toSpend: run.input("amount"), of: run.input("token"), chainID: run.input("network"))
        }
      },
      ChangeDelegation(id: "delegations.revoke.\(family)", delegations: delegations, transactions: transactions) { run in
        try await send(run, "Build the end of the approval", delegations) {
          try await delegations.revoke(run.input("delegate"), token: run.input("token"), chainID: run.input("network"))
        }
      },
      TransferAsDelegate(id: "delegations.transferFrom.\(family)", transactions: transactions) { run in
        try await send(run, "Build the transfer", delegations) {
          try await delegations.transfer(
            run.input("amount"), of: run.input("token"), from: run.input("owner"), to: run.input("to"), chainID: run.input("network")
          )
        }
      }
    ]
  }
  return perNetwork + [
    ChangeDelegation(id: "delegations.approveAndSubmit", delegations: delegations, transactions: transactions) { run in
      try await run.step("Approve and submit") {
        try await delegations.approveAndSubmit(
          run.input("delegate"), toSpend: run.input("amount"), of: run.input("token"), chainID: run.input("network")
        )
      }
    },
    ChangeDelegation(id: "delegations.revokeAndSubmit", delegations: delegations, transactions: transactions) { run in
      try await run.step("Revoke and submit") {
        try await delegations.revokeAndSubmit(run.input("delegate"), token: run.input("token"), chainID: run.input("network"))
      }
    },
    TransferAsDelegate(id: "delegations.transferAndSubmit", transactions: transactions) { run in
      try await run.step("Transfer and submit") {
        try await delegations.transferAndSubmit(
          run.input("amount"), of: run.input("token"), from: run.input("owner"), to: run.input("to"), chainID: run.input("network")
        )
      }
    }
  ]
}

/// The first two steps of a delegation that takes two calls: Portal writes the transactions, then the
/// wallet signs and sends each one.
@MainActor
private func send(
  _ run: RunContext, _ title: String, _ delegations: DelegationCalls, _ build: () async throws -> [DelegationTransaction]
) async throws -> SentTransactions {
  let network = try run.input("network")
  let built = try await run.step(title, build)
  return try await run.step("Sign and send") {
    var hashes: [String] = []
    for transaction in built {
      try await hashes.append(delegations.send(transaction, chainID: network))
    }
    return SentTransactions(hashes: hashes)
  }
}

/// Starts or ends a delegation, then reads it back, because a hash alone doesn't prove the change.
struct ChangeDelegation: UseCase {
  let id: String
  let delegations: DelegationCalls
  let transactions: TransactionCalls
  let change: (RunContext) async throws -> SentTransactions

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network"), delegate = try run.input("delegate"), token = try run.input("token")
    let sent = try await change(run)
    var result = try await sent.result(run, transactions, network)
    let status = try await run.step("Read the delegation") {
      try await delegations.status(of: delegate, token: token, chainID: network)
    }
    let delegation = status.delegations.first { $0.address.caseInsensitiveCompare(delegate) == .orderedSame }
    result["isDelegated"] = delegation != nil
    result["delegatedAmount"] = delegation?.delegateAmount ?? "0"
    return UseCaseOutput(result)
  }
}

/// Spends the token of the owner. The signed-in user is the delegate.
struct TransferAsDelegate: UseCase {
  let id: String
  let transactions: TransactionCalls
  let transfer: (RunContext) async throws -> SentTransactions

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network"), owner = try run.input("owner"), recipient = try run.input("to")
    let sent = try await transfer(run)
    var result = try await sent.result(run, transactions, network)
    result["owner"] = owner
    result["to"] = recipient
    return UseCaseOutput(result)
  }
}
