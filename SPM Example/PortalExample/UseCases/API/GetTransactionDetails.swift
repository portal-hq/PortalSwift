//
//  GetTransactionDetails.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Looks up one transaction of each kind that Portal knows.
struct GetTransactionDetails: UseCase {
  let id = "api.getTransactionDetails"
  let transactions: TransactionCalls

  struct Lookup: Decodable {
    let name: String
    let chain: String
    let hash: String
  }

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let lookups = try JSONDecoder().decode([Lookup].self, from: Data(run.input("transactions").utf8))
    var found: [String: Any] = [:]
    try await run.each(lookups.map { lookup in
      (lookup.name, { found[lookup.name] = try await transactions.details(of: lookup.hash, on: lookup.chain) })
    })
    return UseCaseOutput(["found": found.count, "transactions": found] as [String: Any])
  }
}
