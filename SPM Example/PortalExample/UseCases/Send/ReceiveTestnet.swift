//
//  ReceiveTestnet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct ReceiveTestnet: UseCase {
  let id = "send.receiveTestnet"
  let assets: AssetCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let token = try run.input("token")
    let amount = try run.input("amount")
    return try await UseCaseOutput(assets.receiveTestnet(amount, of: token, chainID: network))
  }
}
