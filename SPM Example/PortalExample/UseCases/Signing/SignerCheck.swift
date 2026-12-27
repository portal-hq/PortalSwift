//
//  SignerCheck.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

extension SigningCalls {
  /// Asks the network who made the signature, and reports it next to the address it should be.
  /// The catalog compares the two, so a signature by any other key fails.
  func checkSigner(
    of signature: String, over content: SignedContent, chainID: String, _ run: RunContext
  ) async throws -> UseCaseOutput {
    let signer = try await run.step("Ask the network who signed it") {
      try await self.signer(of: signature, over: content)
    }
    return try await UseCaseOutput([
      "signature": signature,
      "signer": signer,
      "expectedSigner": signingAddress(chainID: chainID),
      "chainId": chainID
    ])
  }
}
