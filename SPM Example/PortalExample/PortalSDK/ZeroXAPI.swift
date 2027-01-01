//
//  ZeroXAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Trading on one network through 0x. Your 0x key can be saved in the Portal dashboard, or passed
/// with each call, as here.
struct ZeroXAPI: ZeroXCalls {
  let connection: PortalConnection
  /// Without one, Portal uses the key from the dashboard.
  let apiKey: String?

  /// The exchanges that 0x can use on a network.
  func sources(on chainID: String) async throws -> ZeroXSourcesRawResponse {
    let portal = try await connection.portal()

    // docs:start zerox-sources
    let response = try await portal.trading.zeroX.getSources(chainId: chainID, zeroXApiKey: apiKey)
    // docs:end zerox-sources

    return try answer(response.data?.rawResponse, response.error)
  }

  /// What a trade would bring. It has no transaction, so it suits a price that is shown while the
  /// user types.
  func price(_ trade: Trade) async throws -> ZeroXPriceRawResponse {
    let portal = try await connection.portal()

    // docs:start zerox-price
    let request = ZeroXPriceRequest(
      chainId: trade.fromChainID, buyToken: trade.toToken, sellToken: trade.fromToken, sellAmount: trade.amount
    )
    let response = try await portal.trading.zeroX.getPrice(request: request, zeroXApiKey: apiKey)
    // docs:end zerox-price

    return try answer(response.data?.rawResponse, response.error)
  }

  /// A firm offer, with a transaction that is ready to sign.
  func quote(_ trade: Trade) async throws -> ZeroXQuoteRawResponse {
    let portal = try await connection.portal()

    // docs:start zerox-quote
    let request = ZeroXQuoteRequest(
      chainId: trade.fromChainID, buyToken: trade.toToken, sellToken: trade.fromToken, sellAmount: trade.amount
    )
    let response = try await portal.trading.zeroX.getQuote(request: request, zeroXApiKey: apiKey)
    // docs:end zerox-quote

    return try answer(response.data?.rawResponse, response.error)
  }

  /// Takes the offer. Selling a token, unlike the network's own coin, needs an approval first.
  func accept(_ quote: ZeroXQuoteRawResponse, chainID: String) async throws -> String {
    let portal = try await connection.portal()

    // docs:start zerox-trade
    if let allowance = quote.issues?.allowance { throw ZeroXError.needsApproval(spender: allowance.spender) }
    let written = quote.transaction
    let transaction = ETHTransactionParam(from: written.from, to: written.to, value: written.value, data: written.data)
    let response = try await portal.request(chainId: chainID, method: .eth_sendTransaction, params: [transaction])
    guard let hash = response.result as? String else { throw TransactionError.noHash }
    // docs:end zerox-trade

    return hash
  }

  // MARK: - Before `portal.trading`

  /// The older way to trade, kept so that apps that still use it are tested. New code uses the calls above.
  @available(*, deprecated)
  func deprecatedSources(on chainID: String) async throws -> [String: String] {
    try await PortalSwaps(apiKey: requiredKey(), portal: connection.portal()).getSources(forChainId: chainID)
  }

  @available(*, deprecated)
  func deprecatedQuote(_ trade: Trade) async throws -> Quote {
    let arguments = QuoteArgs(buyToken: trade.toToken, sellToken: trade.fromToken, sellAmount: trade.amount)
    return try await PortalSwaps(apiKey: requiredKey(), portal: connection.portal()).getQuote(args: arguments, forChainId: trade.fromChainID)
  }

  @available(*, deprecated)
  func accept(_ quote: Quote, chainID: String) async throws -> String {
    let portal = try await connection.portal()
    let response = try await portal.request(chainId: chainID, method: .eth_sendTransaction, params: [quote.transaction])
    guard let hash = response.result as? String else { throw TransactionError.noHash }
    return hash
  }

  private func requiredKey() throws -> String {
    guard let apiKey else { throw ZeroXError.noKey }
    return apiKey
  }

  /// 0x can refuse without an error being thrown. The reason is then in the response.
  private func answer<Answer>(_ answer: Answer?, _ error: String?) throws -> Answer {
    guard let answer else { throw ZeroXError.refused(error) }
    return answer
  }
}

enum ZeroXError: LocalizedError {
  case refused(String?)
  case needsApproval(spender: String)
  case noKey

  var errorDescription: String? {
    switch self {
    case let .refused(reason): return "0x refused: \(reason ?? "the response has no reason")"
    case let .needsApproval(spender): return "The wallet has to approve \(spender) for this token first"
    case .noKey: return "This needs a 0x key: SWAPS_API_KEY in Secrets.xcconfig"
    }
  }
}

protocol ZeroXCalls {
  func sources(on chainID: String) async throws -> ZeroXSourcesRawResponse
  func price(_ trade: Trade) async throws -> ZeroXPriceRawResponse
  func quote(_ trade: Trade) async throws -> ZeroXQuoteRawResponse
  func accept(_ quote: ZeroXQuoteRawResponse, chainID: String) async throws -> String
  func deprecatedSources(on chainID: String) async throws -> [String: String]
  func deprecatedQuote(_ trade: Trade) async throws -> Quote
  func accept(_ quote: Quote, chainID: String) async throws -> String
}
