//
//  SigningAnswers.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Asks before a signature, whatever the setting is, and the user approves it.
struct ApproveSigning: UseCase {
  let id = "qa.approval.approve"
  let signing: SigningCalls
  let approvals: SigningApprovals

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let message = try run.input("message")
    let network = try run.input("network")
    let signature = try await run.wait("Approve the request") {
      try await approvals.ask { try await signing.personalSign(message, chainID: network) }
    }
    return try await signing.checkSigner(of: signature, over: .message(message), chainID: network, run)
  }
}

/// The same, and the user rejects it. Nothing may be signed.
struct RejectSigning: UseCase {
  let id = "qa.approval.reject"
  let signing: SigningCalls
  let approvals: SigningApprovals

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let message = try run.input("message")
    let network = try run.input("network")
    let failure = try await run.wait("Reject the request") {
      do {
        _ = try await approvals.ask { try await signing.personalSign(message, chainID: network) }
      } catch ProviderSigningError.userDeclinedApproval {
        return ExpectedFailure(ProviderSigningError.userDeclinedApproval)
      }
      throw DidNotFail()
    }
    return UseCaseOutput(failure)
  }
}
