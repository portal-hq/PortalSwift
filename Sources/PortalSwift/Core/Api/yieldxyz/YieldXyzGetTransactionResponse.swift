//
//  YieldXyzGetTransactionResponse.swift
//  PortalSwift
//
//  Created by Ahmed Ragab on 20/10/2025.
//

import Foundation

/// Response for fetching a single yield action transaction by ID
public struct YieldXyzGetTransactionResponse: Codable {
  public let data: YieldXyzGetTransactionData?
  public let metadata: YieldXyzGetTransactionMetadata?
  public let error: String?

  public init(data: YieldXyzGetTransactionData? = nil, metadata: YieldXyzGetTransactionMetadata? = nil, error: String? = nil) {
    self.data = data
    self.metadata = metadata
    self.error = error
  }
}

public struct YieldXyzGetTransactionData: Codable {
  public let rawResponse: YieldXyzGetTransactionRawResponse

  public init(rawResponse: YieldXyzGetTransactionRawResponse) {
    self.rawResponse = rawResponse
  }
}

/// Mirrors a single transaction object returned by the Yield.xyz actions API.
public struct YieldXyzGetTransactionRawResponse: Codable {
  public let id: String
  public let title: String
  public let network: String
  public let status: YieldXyzActionTransactionStatus
  public let type: YieldXyzActionTransactionType
  public let hash: String?
  public let createdAt: String
  public let broadcastedAt: String?
  public let signedTransaction: String?
  /// The transaction to sign. Yield.xyz sends a string, or an object for some non-EVM chains. An
  /// object arrives here re-encoded as JSON text: its keys are sorted, and a number can be written
  /// differently (`1.0` as `1`). An integer too large for 64 bits loses precision.
  public let unsignedTransaction: String?
  public let stepIndex: Int
  public let gasEstimate: String?

  public init(
    id: String,
    title: String,
    network: String,
    status: YieldXyzActionTransactionStatus,
    type: YieldXyzActionTransactionType,
    hash: String? = nil,
    createdAt: String,
    broadcastedAt: String? = nil,
    signedTransaction: String? = nil,
    unsignedTransaction: String? = nil,
    stepIndex: Int,
    gasEstimate: String? = nil
  ) {
    self.id = id
    self.title = title
    self.network = network
    self.status = status
    self.type = type
    self.hash = hash
    self.createdAt = createdAt
    self.broadcastedAt = broadcastedAt
    self.signedTransaction = signedTransaction
    self.unsignedTransaction = unsignedTransaction
    self.stepIndex = stepIndex
    self.gasEstimate = gasEstimate
  }

  private enum CodingKeys: String, CodingKey {
    case id, title, network, status, type, hash, createdAt, broadcastedAt, signedTransaction, unsignedTransaction
    case stepIndex, gasEstimate
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.id = try container.decode(String.self, forKey: .id)
    self.title = try container.decode(String.self, forKey: .title)
    self.network = try container.decode(String.self, forKey: .network)
    self.status = try container.decode(YieldXyzActionTransactionStatus.self, forKey: .status)
    self.type = try container.decode(YieldXyzActionTransactionType.self, forKey: .type)
    self.hash = try container.decodeIfPresent(String.self, forKey: .hash)
    self.createdAt = try container.decode(String.self, forKey: .createdAt)
    self.broadcastedAt = try container.decodeIfPresent(String.self, forKey: .broadcastedAt)
    self.signedTransaction = try container.decodeIfPresent(String.self, forKey: .signedTransaction)
    self.unsignedTransaction = try YieldXyzUnsignedTransaction.decodeIfPresent(from: container, forKey: .unsignedTransaction)
    self.stepIndex = try container.decode(Int.self, forKey: .stepIndex)
    self.gasEstimate = try container.decodeIfPresent(String.self, forKey: .gasEstimate)
  }
}

public struct YieldXyzGetTransactionMetadata: Codable {
  public let clientId: String?
  public let transactionId: String?

  public init(clientId: String? = nil, transactionId: String? = nil) {
    self.clientId = clientId
    self.transactionId = transactionId
  }
}
