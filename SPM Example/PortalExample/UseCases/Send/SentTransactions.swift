//
//  SentTransactions.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

extension SentTransactions {
  /// Waits for each transaction. The last one is the change itself, the ones before it prepare it.
  @MainActor
  func result(_ run: RunContext, _ transactions: TransactionCalls, _ network: String) async throws -> [String: Any] {
    let outcomes = try await run.step("Wait for the network") {
      var outcomes: [TransactionOutcome] = []
      for hash in hashes {
        try await outcomes.append(transactions.outcome(of: hash, chainID: network))
      }
      return outcomes
    }
    let outcome = outcomes.isEmpty || outcomes.contains(.failed) ? TransactionOutcome.failed : .success
    var result: [String: Any] = ["txHash": hashes.last ?? "", "outcome": outcome.rawValue]
    if hashes.count > 1 { result["allHashes"] = hashes }
    if !progress.isEmpty { result["progress"] = progress }
    return result
  }
}
