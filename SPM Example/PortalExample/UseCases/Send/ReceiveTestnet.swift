//
//  ReceiveTestnet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct ReceiveTestnet: UseCase {
  let id = "send.receiveTestnet"
  let assets: AssetCalls
  let memory: FaucetMemory

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let token = try run.input("token")
    let amount = try run.input("amount")
    let answer = try await assets.receiveTestnet(amount, of: token, chainID: network)
    try await memory.keep(.init(
      wallet: assets.address(on: network), network: network, token: token, amount: amount, txHash: answer.data?.txHash ?? ""
    ))
    return UseCaseOutput(answer)
  }
}
