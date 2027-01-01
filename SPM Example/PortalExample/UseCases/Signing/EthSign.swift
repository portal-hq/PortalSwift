//
//  EthSign.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct EthSign: UseCase {
  let id = "signing.ethSign"
  let signing: SigningCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let message = try run.input("message")
    let network = try run.input("network")
    let signature = try await run.step("Sign the message") {
      try await signing.ethSign(message, chainID: network)
    }
    return try await signing.checkSigner(of: signature, over: .message(message), chainID: network, run)
  }
}
