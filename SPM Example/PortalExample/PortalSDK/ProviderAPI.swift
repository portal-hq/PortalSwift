//
//  ProviderAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Talking to a network's node through Portal.
struct ProviderAPI: ProviderCalls {
  let connection: PortalConnection

  func address(on chainID: String) async throws -> String {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }
    return address
  }

  /// Sends one JSON-RPC request to the node, and returns what it answers.
  func ask(_ method: String, _ params: [Any], chainID: String) async throws -> NodeAnswer {
    let portal = try await connection.portal()
    guard let method = PortalRequestMethod(rawValue: method) else { throw ProviderError.unknownMethod(method) }

    // docs:start rpc-request
    let response = try await portal.request(chainId: chainID, method: method, params: params)
    // docs:end rpc-request

    return NodeAnswer(response.result)
  }

  /// Runs one of the older `eth…` helpers, which answer in a callback and use the current network.
  /// New code uses `request`, as above.
  @available(*, deprecated)
  func help(_ helper: EthHelper, _ transaction: ETHTransactionParam, message: String, typedData: String) async throws -> NodeAnswer {
    let portal = try await connection.portal()
    return try await withCheckedThrowingContinuation { continuation in
      func answer(_ value: Any?, _ error: Error?) {
        if let value {
          continuation.resume(returning: NodeAnswer(value))
        } else {
          continuation.resume(throwing: error ?? ProviderError.noAnswer)
        }
      }

      switch helper {
      case .gasPrice: portal.ethGasPrice { answer($0.data?.result, $0.error) }
      case .estimateGas: portal.ethEstimateGas(transaction: transaction) { answer($0.data?.result, $0.error) }
      case .getBalance: portal.ethGetBalance { answer($0.data?.result, $0.error) }
      case .signTransaction: portal.ethSignTransaction(transaction: transaction) { answer($0.data?.result, $0.error) }
      case .sendTransaction: portal.ethSendTransaction(transaction: transaction) { answer($0.data?.result, $0.error) }
      case .sign: portal.ethSign(message: message) { answer($0.data?.result, $0.error) }
      case .signTypedDataV3: portal.ethSignTypedDataV3(message: typedData) { answer($0.data?.result, $0.error) }
      case .signTypedData: portal.ethSignTypedData(message: typedData) { answer($0.data?.result, $0.error) }
      case .personalSign: portal.personalSign(message: message) { answer($0.data?.result, $0.error) }
      }
    }
  }

  /// The network the older helpers use. `request` takes it with each call instead.
  @available(*, deprecated)
  func useNetwork(_ chainID: String) async throws {
    guard let number = chainID.split(separator: ":").last.flatMap({ Int($0) }) else { return }
    try await connection.portal().setChainId(to: number)
  }
}

enum EthHelper: String, CaseIterable {
  case gasPrice = "ethGasPrice"
  case estimateGas = "ethEstimateGas"
  case getBalance = "ethGetBalance"
  case signTransaction = "ethSignTransaction"
  case sendTransaction = "ethSendTransaction"
  case sign = "ethSign"
  case signTypedDataV3 = "ethSignTypedDataV3"
  case signTypedData = "ethSignTypedData"
  case personalSign
}

/// What came back: a value, or the node's own refusal. Without both, the node found nothing.
struct NodeAnswer {
  let value: Any?
  let refusal: String?

  /// The SDK has a type for each kind of answer. They all have the fields of JSON-RPC.
  init(_ answer: Any) {
    func field(_ name: String, of object: Any) -> Any? {
      guard let value = Mirror(reflecting: object).children.first(where: { $0.label == name })?.value else { return nil }
      let mirror = Mirror(reflecting: value)
      return mirror.displayStyle == .optional ? mirror.children.first?.value : value
    }

    let isResponse = field("jsonrpc", of: answer) != nil
    value = isResponse ? field("result", of: answer) : answer
    refusal = isResponse ? field("error", of: answer).flatMap { field("message", of: $0) as? String } : nil
  }
}

enum ProviderError: LocalizedError {
  case unknownMethod(String)
  case noAnswer

  var errorDescription: String? {
    switch self {
    case let .unknownMethod(name): return "The SDK doesn't know the method \(name)"
    case .noAnswer: return "The SDK gave neither a result nor an error"
    }
  }
}

protocol ProviderCalls {
  func address(on chainID: String) async throws -> String
  func ask(_ method: String, _ params: [Any], chainID: String) async throws -> NodeAnswer
  func help(_ helper: EthHelper, _ transaction: ETHTransactionParam, message: String, typedData: String) async throws -> NodeAnswer
  func useNetwork(_ chainID: String) async throws
}
