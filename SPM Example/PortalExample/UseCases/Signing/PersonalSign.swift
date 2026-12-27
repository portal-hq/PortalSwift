//
//  PersonalSign.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct PersonalSign: UseCase {
  let id = "signing.personalSign"
  let signing: SigningCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let message = try run.input("message")
    let network = try run.input("network")

    let signature = try await run.step("Sign the message") {
      try await signing.personalSign(message, chainID: network)
    }
    let signer = try await run.step("Ask the network who signed it") {
      try await signing.signer(of: signature, message: message)
    }
    return try await UseCaseOutput([
      "signature": signature,
      "signer": signer,
      "expectedSigner": signing.signingAddress(chainID: network),
      "message": message,
      "chainId": network
    ])
  }
}
