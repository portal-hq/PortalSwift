//
//  EthHelpers.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Runs the SDK's older `eth…` helpers, one step for each.
struct EthHelpers: UseCase {
  let id = "provider.ethHelpers"
  let provider: ProviderCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let address = try await provider.address(on: network)
    try await provider.useNetwork(network)
    // Sends nothing to the wallet itself, so it costs only the gas.
    let transaction = ETHTransactionParam(from: address, to: address, value: "0x0", data: "0x")
    let typedData = try TypedMessage(contents: "Hello from Portal", chainID: network).json()
    var answers: [String: Any] = [:]

    try await run.each(EthHelper.allCases.map { helper in
      (helper.rawValue, {
        let answer = try await provider.help(helper, transaction, message: "0xdeadbeef", typedData: typedData)
        if let refusal = answer.refusal { throw NodeRefused(reason: refusal) }
        answers[helper.rawValue] = answer.value
      })
    })
    return UseCaseOutput(answers)
  }
}
