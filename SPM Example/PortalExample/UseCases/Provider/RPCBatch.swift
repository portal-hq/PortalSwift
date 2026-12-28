//
//  RPCBatch.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Asks a node one question with every read method that nodes still answer, one step for each.
struct RPCBatch: UseCase {
  let id = "provider.rpcBatch"
  let provider: ProviderCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    let address = try await provider.address(on: network)
    // The questions about a block and a transaction use ones that this node certainly has.
    let latest = try await run.step("Find the latest block") {
      try await ResultTree(provider.ask("eth_getBlockByNumber", ["latest", false], chainID: network).value as Any)
    }
    let block = latest["hash"]?.leafText ?? "", transaction = latest["transactions.0"]?.leafText ?? ""
    var answers: [String: Any] = [:]

    try await run.each(questions(address, block, transaction).map { question in
      (question.method, {
        let answer = try await provider.ask(question.method, question.params, chainID: network)
        if let refusal = answer.refusal { throw NodeRefused(reason: refusal) }
        answers[question.method] = answer.value ?? "Nothing found"
      })
    })
    return UseCaseOutput(["answered": answers.count, "answers": answers] as [String: Any])
  }

  private func questions(_ address: String, _ block: String, _ transaction: String) -> [(method: String, params: [Any])] {
    let call = ["from": address, "to": address, "value": "0x0"]
    return [
      ("eth_accounts", []),
      ("eth_requestAccounts", []),
      ("eth_chainId", []),
      ("net_version", []),
      ("net_listening", []),
      ("web3_clientVersion", []),
      ("web3_sha3", ["0x68656c6c6f20776f726c64"]),
      ("eth_protocolVersion", []),
      ("eth_blockNumber", []),
      ("eth_gasPrice", []),
      ("eth_getBalance", [address, "latest"]),
      ("eth_getCode", [address, "latest"]),
      ("eth_getStorageAt", [address, "0x0", "latest"]),
      ("eth_getTransactionCount", [address, "latest"]),
      ("eth_call", [call, "latest"]),
      ("eth_estimateGas", [call]),
      ("eth_getBlockByNumber", ["latest", false]),
      ("eth_getBlockByHash", [block, false]),
      ("eth_getBlockTransactionCountByNumber", ["latest"]),
      ("eth_getBlockTransactionCountByHash", [block]),
      ("eth_getTransactionByHash", [transaction]),
      ("eth_getTransactionReceipt", [transaction]),
      ("eth_getTransactionByBlockNumberAndIndex", ["latest", "0x0"]),
      ("eth_getTransactionByBlockHashAndIndex", [block, "0x0"]),
      ("eth_getUncleCountByBlockNumber", ["latest"]),
      ("eth_getUncleCountByBlockHash", [block]),
      ("eth_getUncleByBlockNumberAndIndex", ["latest", "0x0"]),
      ("eth_getUncleByBlockHashAndIndex", [block, "0x0"]),
      ("eth_getLogs", [["fromBlock": "latest", "address": address]]),
      ("eth_newFilter", [["fromBlock": "latest", "address": address]]),
      ("eth_newBlockFilter", []),
      ("eth_newPendingTransactionFilter", [])
    ]
  }
}

struct NodeRefused: LocalizedError {
  let reason: String
  var errorDescription: String? { "The node refused: \(reason)" }
}
