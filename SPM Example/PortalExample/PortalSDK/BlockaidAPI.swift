//
//  BlockaidAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Asking Blockaid if something is safe before the wallet signs it or the person opens it.
struct BlockaidAPI: BlockaidCalls {
  let connection: PortalConnection

  /// `data` and `value` are hex.
  func scanTransaction(
    from sender: String, to recipient: String, data: String, value: String, chainID: String
  ) async throws -> BlockaidScanEVMRawResponse {
    let portal = try await connection.portal()

    // docs:start blockaid-scan-evm
    let transaction = BlockaidScanEVMTransactionData(from: sender, to: recipient, data: data, value: value)
    let request = BlockaidScanEVMRequest(chain: chainID, data: transaction, options: [.simulation, .validation])
    let response = try await portal.security.blockaid.scanEVMTx(request: request)
    // docs:end blockaid-scan-evm

    return try answer(response.data?.rawResponse)
  }

  /// `transaction` is a Solana transaction in base58.
  func scanSolanaTransaction(_ transaction: String, account: String, chainID: String) async throws -> BlockaidSolanaResult {
    let portal = try await connection.portal()

    // docs:start blockaid-scan-solana
    let request = BlockaidScanSolanaRequest(
      accountAddress: account,
      transactions: [transaction],
      encoding: .base58,
      chain: chainID,
      options: [.simulation, .validation],
      method: "signAndSendTransaction"
    )
    let response = try await portal.security.blockaid.scanSolanaTx(request: request)
    // docs:end blockaid-scan-solana

    return try answer(response.data?.rawResponse.result, response.data?.rawResponse.error)
  }

  func scanAddress(_ address: String, chainID: String) async throws -> BlockaidScanAddressRawResponse {
    let portal = try await connection.portal()

    // docs:start blockaid-scan-address
    let response = try await portal.security.blockaid.scanAddress(request: BlockaidScanAddressRequest(address: address, chain: chainID))
    // docs:end blockaid-scan-address

    return try answer(response.data?.rawResponse)
  }

  func scanTokens(_ contracts: [String], chainID: String) async throws -> [BlockaidTokenResult] {
    let portal = try await connection.portal()

    // docs:start blockaid-scan-tokens
    let response = try await portal.security.blockaid.scanTokens(request: BlockaidScanTokensRequest(chain: chainID, tokens: contracts))
    // docs:end blockaid-scan-tokens

    return try answer(response.data?.rawResponse.results).values.sorted { $0.address < $1.address }
  }

  func scanURL(_ url: String) async throws -> BlockaidScanURLRawResponse {
    let portal = try await connection.portal()

    // docs:start blockaid-scan-url
    let response = try await portal.security.blockaid.scanURL(request: BlockaidScanURLRequest(url: url))
    // docs:end blockaid-scan-url

    return try answer(response.data?.rawResponse)
  }

  private func answer<Answer>(_ answer: Answer?, _ error: String? = nil) throws -> Answer {
    guard let answer else { throw ScanError.noAnswer(error) }
    return answer
  }
}

protocol BlockaidCalls {
  func scanTransaction(
    from sender: String, to recipient: String, data: String, value: String, chainID: String
  ) async throws -> BlockaidScanEVMRawResponse
  func scanSolanaTransaction(_ transaction: String, account: String, chainID: String) async throws -> BlockaidSolanaResult
  func scanAddress(_ address: String, chainID: String) async throws -> BlockaidScanAddressRawResponse
  func scanTokens(_ contracts: [String], chainID: String) async throws -> [BlockaidTokenResult]
  func scanURL(_ url: String) async throws -> BlockaidScanURLRawResponse
}
