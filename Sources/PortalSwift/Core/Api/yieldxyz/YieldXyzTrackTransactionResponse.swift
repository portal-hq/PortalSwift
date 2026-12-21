//
//  YieldXyzTrackTransactionResponse.swift
//  PortalSwift
//
//  Created by Ahmed Ragab on 20/10/2025.
//

import Foundation

/// Response from submitting a transaction hash
public struct YieldXyzTrackTransactionResponse: Codable {
  public let data: YieldXyzTrackTransactionData?
  public let error: String?

  public init(data: YieldXyzTrackTransactionData? = nil, error: String? = nil) {
    self.data = data
    self.error = error
  }
}

public struct YieldXyzTrackTransactionData: Codable {
  public let rawResponse: YieldXyzTrackTransactionRawResponse

  public init(rawResponse: YieldXyzTrackTransactionRawResponse) {
    self.rawResponse = rawResponse
  }
}

public struct YieldXyzTrackTransactionRawResponse: Codable {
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
