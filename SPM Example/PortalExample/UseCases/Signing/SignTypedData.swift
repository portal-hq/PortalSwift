//
//  SignTypedData.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct SignTypedData: UseCase {
  let id = "signing.signTypedDataV4"
  let signing: SigningCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let chainNumber = network.split(separator: ":").last.flatMap { UInt64($0) } ?? 0
    let message = try TypedMessage(contents: run.input("message"), chainNumber: chainNumber)
    let signature = try await run.step("Sign the typed data") {
      try await signing.signTypedData(message, chainID: network)
    }
    return try await signing.checkSigner(of: signature, over: .typed(message), chainID: network, run)
  }
}
