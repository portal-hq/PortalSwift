//
//  HypernativeUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

func hypernativeUseCases(_ hypernative: HypernativeCalls) -> [UseCase] {
  [
    ScanTransactions(hypernative: hypernative),
    SingleCall("hypernative.scanAddresses") { try await ["addresses": hypernative.scanAddresses($0.list("addresses"))] },
    SingleCall("hypernative.scanNfts") { try await ["nfts": hypernative.scanNFTs($0.list("contracts"), chainID: $0.input("network"))] },
    SingleCall("hypernative.scanTokens") { try await ["tokens": hypernative.scanTokens($0.list("contracts"), chainID: $0.input("network"))] },
    SingleCall("hypernative.scanUrl") { try await hypernative.scanURL($0.input("url")) }
  ]
}

/// Scans one transaction that is known to be bad, one that does nothing, a message and a Solana
/// transaction. A scanner that called everything safe would pass without the first one.
struct ScanTransactions: UseCase {
  let id = "hypernative.scanTransactions"
  let hypernative: HypernativeCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network"), sender = try run.input("from"), contract = try run.input("to")
    let approval = try run.input("approval"), harmlessContract = try run.input("harmlessTo")
    let typedData = try run.input("typedData"), solana = try run.input("solanaTransaction")

    var answers: [String: Any] = [:]
    try await run.each([
      ("A malicious approval", {
        answers["malicious"] = try await hypernative.scanTransaction(from: sender, to: contract, input: approval, chainID: network)
      }),
      ("A harmless transaction", {
        answers["harmless"] = try await hypernative.scanTransaction(from: sender, to: harmlessContract, input: "0x", chainID: network)
      }),
      ("A typed message", {
        answers["typedData"] = try await hypernative.scanTypedData(typedData, signer: sender, chainID: network)
      }),
      ("A Solana transaction", {
        answers["solana"] = try await hypernative.scanSolanaTransaction(solana)
      })
    ])
    return UseCaseOutput(answers)
  }
}
