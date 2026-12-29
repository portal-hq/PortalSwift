//
//  LifiAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// What to trade for what. `amount` is in the token's smallest unit.
struct Trade {
  let fromChainID: String
  let toChainID: String
  let fromToken: String
  let toToken: String
  let amount: String
}

/// Trading and bridging through LiFi. `trade` does everything in one call. The others are its parts,
/// for an app that shows the routes or follows each step itself.
struct LifiAPI: LifiCalls {
  let connection: PortalConnection

  /// The best way to make a trade, with a transaction that is ready to sign.
  func quote(_ trade: Trade) async throws -> LifiStep {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(trade.fromChainID) else { throw SigningError.noAddress(chainID: trade.fromChainID) }

    // docs:start lifi-quote
    let request = LifiQuoteRequest(
      fromChain: trade.fromChainID,
      toChain: trade.toChainID,
      fromToken: trade.fromToken,
      toToken: trade.toToken,
      fromAddress: address,
      fromAmount: trade.amount
    )
    let response = try await portal.trading.lifi.getQuote(request: request)
    // docs:end lifi-quote

    return try answer(response.data?.rawResponse, response.error)
  }

  /// Several ways to make a trade, the recommended one first. They have no transactions yet.
  func routes(_ trade: Trade) async throws -> [LifiRoute] {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(trade.fromChainID) else { throw SigningError.noAddress(chainID: trade.fromChainID) }

    // docs:start lifi-routes
    let request = LifiRoutesRequest(
      fromChainId: trade.fromChainID,
      fromAmount: trade.amount,
      fromTokenAddress: trade.fromToken,
      toChainId: trade.toChainID,
      toTokenAddress: trade.toToken,
      fromAddress: address
    )
    let response = try await portal.trading.lifi.getRoutes(request: request)
    // docs:end lifi-routes

    return try answer(response.data?.rawResponse.routes, response.error)
  }

  /// The same step of a route, now with a transaction that is ready to sign.
  func prepared(_ step: LifiStep) async throws -> LifiStep {
    let portal = try await connection.portal()

    // docs:start lifi-route-step
    let response = try await portal.trading.lifi.getRouteStep(request: step)
    // docs:end lifi-route-step

    return try answer(response.data?.rawResponse, response.error)
  }

  func send(_ step: LifiStep) async throws -> String {
    let portal = try await connection.portal()

    // docs:start lifi-send
    let written = try JSONDecoder().decode(StepTransaction.self, from: JSONEncoder().encode(step))
    guard let unsigned = written.transactionRequest else { throw LifiError.nothingToSign }
    let transaction = ETHTransactionParam(from: unsigned.from, to: unsigned.to, value: unsigned.value ?? "0x0", data: unsigned.data ?? "0x")
    let response = try await portal.request(chainId: step.action.fromChainId, method: .eth_sendTransaction, params: [transaction])
    guard let hash = response.result as? String else { throw TransactionError.noHash }
    // docs:end lifi-send

    return hash
  }

  func status(of hash: String, from chainID: String) async throws -> LifiStatusRawResponse {
    let portal = try await connection.portal()

    // docs:start lifi-status
    let response = try await portal.trading.lifi.getStatus(request: LifiStatusRequest(txHash: hash, fromChain: chainID))
    // docs:end lifi-status

    return try answer(response.data?.rawResponse, response.error)
  }

  /// Returns when the trade has arrived, and throws when it failed or took too long.
  func arrival(of hash: String, from chainID: String) async throws -> LifiStatusRawResponse {
    let portal = try await connection.portal()

    // docs:start lifi-poll-status
    let status = try await portal.trading.lifi.pollStatus(request: LifiStatusRequest(txHash: hash, fromChain: chainID))
    // docs:end lifi-poll-status

    return status
  }

  /// Finds a route, signs and sends each step, and waits until the trade has arrived.
  func trade(_ trade: Trade) async throws -> SentTransactions {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(trade.fromChainID) else { throw SigningError.noAddress(chainID: trade.fromChainID) }
    let progress = ProgressLines()

    // docs:start lifi-trade-asset
    let params = LifiTradeAssetParams(
      fromChain: trade.fromChainID,
      toChain: trade.toChainID,
      fromToken: trade.fromToken,
      toToken: trade.toToken,
      amount: trade.amount,
      fromAddress: address,
      onProgress: { status, data in progress.add(status.rawValue, data.stepIndex, data.totalSteps) }
    )
    let result = try await portal.trading.lifi.tradeAsset(params: params)
    // docs:end lifi-trade-asset

    return SentTransactions(hashes: result.hashes, progress: progress.lines)
  }

  /// The part of a step that the wallet signs.
  private struct StepTransaction: Decodable {
    struct Unsigned: Decodable {
      let from: String
      let to: String
      let value: String?
      let data: String?
    }

    let transactionRequest: Unsigned?
  }

  /// LiFi can refuse without an error being thrown. The reason is then in the response.
  private func answer<Answer>(_ answer: Answer?, _ error: String?) throws -> Answer {
    guard let answer else { throw LifiError.refused(error) }
    return answer
  }
}

enum LifiError: LocalizedError {
  case refused(String?)
  case noRoute
  case nothingToSign

  var errorDescription: String? {
    switch self {
    case let .refused(reason): return "LiFi refused: \(reason ?? "the response has no reason")"
    case .noRoute: return "LiFi found no route for this trade"
    case .nothingToSign: return "The step has no transaction to sign"
    }
  }
}

protocol LifiCalls {
  func quote(_ trade: Trade) async throws -> LifiStep
  func routes(_ trade: Trade) async throws -> [LifiRoute]
  func prepared(_ step: LifiStep) async throws -> LifiStep
  func send(_ step: LifiStep) async throws -> String
  func status(of hash: String, from chainID: String) async throws -> LifiStatusRawResponse
  func arrival(of hash: String, from chainID: String) async throws -> LifiStatusRawResponse
  func trade(_ trade: Trade) async throws -> SentTransactions
}
