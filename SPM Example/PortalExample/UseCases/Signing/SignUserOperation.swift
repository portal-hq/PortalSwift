//
//  SignUserOperation.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct SignUserOperation: UseCase {
  let id = "signing.signUserOperation"
  let signing: SigningCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    try await UseCaseOutput(signing.signUserOperation(callData: run.input("callData"), chainID: run.input("network")))
  }
}
