//
//  RawSign.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct RawSign: UseCase {
  let id = "signing.rawSign"
  let signing: SigningCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let hash = try run.input("hash")
    let network = try run.input("network")
    let signature = try await run.step("Sign the hash") {
      try await signing.rawSign(hash, chainID: network)
    }
    return try await signing.checkSigner(of: signature, over: .hash(hash), chainID: network, run)
  }
}
