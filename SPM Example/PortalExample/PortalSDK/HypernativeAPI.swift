//
//  HypernativeAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Asking Hypernative if something is safe before the wallet signs it or the person opens it.
struct HypernativeAPI: HypernativeCalls {
  let connection: PortalConnection

  /// `input` is the data of the transaction, in hex.
  func scanTransaction(from sender: String, to contract: String, input: String, chainID: String) async throws -> ScanEVMRiskData {
    let portal = try await connection.portal()

    // docs:start hypernative-scan-evm
    let transaction = ScanEVMTransaction(chain: chainID, fromAddress: sender, toAddress: contract, input: input, value: 0)
    let response = try await portal.security.hypernative.scanEVMTx(request: ScanEVMRequest(transaction: transaction))
    // docs:end hypernative-scan-evm

    return try answer(response.data?.rawResponse.data, response.data?.rawResponse.error ?? response.error)
  }

  /// `typedData` is the EIP-712 message as JSON.
  func scanTypedData(_ typedData: String, signer: String, chainID: String) async throws -> ScanEip712RiskData {
    let portal = try await connection.portal()

    // docs:start hypernative-scan-typed-data
    let message = try JSONDecoder().decode(ScanEip712TypedData.self, from: Data(typedData.utf8))
    let request = ScanEip712Request(walletAddress: signer, chainId: chainID, eip712Message: message)
    let response = try await portal.security.hypernative.scanEip712Tx(request: request)
    // docs:end hypernative-scan-typed-data

    return try answer(response.data?.rawResponse.data, response.data?.rawResponse.error ?? response.error)
  }

  /// `transaction` is a signed or unsigned Solana transaction in base64.
  func scanSolanaTransaction(_ transaction: String) async throws -> ScanSolanaRiskData {
    let portal = try await connection.portal()

    // docs:start hypernative-scan-solana
    let request = ScanSolanaRequest(transaction: ScanSolanaTransaction(rawTransaction: transaction, version: "0"), showFullFindings: true)
    let response = try await portal.security.hypernative.scanSolanaTx(request: request)
    // docs:end hypernative-scan-solana

    return try answer(response.data?.rawResponse.data, response.data?.rawResponse.error ?? response.error)
  }

  func scanAddresses(_ addresses: [String]) async throws -> [ScanAddressesItem] {
    let portal = try await connection.portal()

    // docs:start hypernative-scan-addresses
    let response = try await portal.security.hypernative.scanAddresses(request: ScanAddressesRequest(addresses: addresses))
    // docs:end hypernative-scan-addresses

    return try answer(response.data?.rawResponse, response.error)
  }

  func scanNFTs(_ contracts: [String], chainID: String) async throws -> [ScanNftsResponseItem] {
    let portal = try await connection.portal()

    // docs:start hypernative-scan-nfts
    let request = ScanNftsRequest(nfts: contracts.map { ScanNftsRequestItem(address: $0, evmChainId: chainID) })
    let response = try await portal.security.hypernative.scanNfts(request: request)
    // docs:end hypernative-scan-nfts

    return try answer(response.data?.rawResponse.data?.nfts, response.data?.rawResponse.error ?? response.error)
  }

  func scanTokens(_ contracts: [String], chainID: String) async throws -> [ScanTokensResponseItem] {
    let portal = try await connection.portal()

    // docs:start hypernative-scan-tokens
    let request = ScanTokensRequest(tokens: contracts.map { ScanTokensRequestItem(address: $0, evmChainId: chainID) })
    let response = try await portal.security.hypernative.scanTokens(request: request)
    // docs:end hypernative-scan-tokens

    return try answer(response.data?.rawResponse.data?.tokens, response.data?.rawResponse.error ?? response.error)
  }

  func scanURL(_ url: String) async throws -> ScanUrlDataContent {
    let portal = try await connection.portal()

    // docs:start hypernative-scan-url
    let response = try await portal.security.hypernative.scanURL(request: ScanUrlRequest(url: url))
    // docs:end hypernative-scan-url

    return try answer(response.data?.rawResponse.data, response.data?.rawResponse.error ?? response.error)
  }

  /// A scan can fail without an error being thrown. The reason is then in the response.
  private func answer<Answer>(_ answer: Answer?, _ error: String?) throws -> Answer {
    guard let answer else { throw ScanError.noAnswer(error) }
    return answer
  }
}

enum ScanError: LocalizedError {
  case noAnswer(String?)

  var errorDescription: String? {
    switch self {
    case let .noAnswer(reason): return "The scan gave no answer: \(reason ?? "the response has no reason")"
    }
  }
}

protocol HypernativeCalls {
  func scanTransaction(from sender: String, to contract: String, input: String, chainID: String) async throws -> ScanEVMRiskData
  func scanTypedData(_ typedData: String, signer: String, chainID: String) async throws -> ScanEip712RiskData
  func scanSolanaTransaction(_ transaction: String) async throws -> ScanSolanaRiskData
  func scanAddresses(_ addresses: [String]) async throws -> [ScanAddressesItem]
  func scanNFTs(_ contracts: [String], chainID: String) async throws -> [ScanNftsResponseItem]
  func scanTokens(_ contracts: [String], chainID: String) async throws -> [ScanTokensResponseItem]
  func scanURL(_ url: String) async throws -> ScanUrlDataContent
}
