//
//  YieldXyzEnterYieldResponse.swift
//  PortalSwift
//
//  Created by Ahmed Ragab on 20/10/2025.
//

import AnyCodable
import Foundation

/// Response from entering a yield opportunity
public struct YieldXyzEnterYieldResponse: Codable {
  public let data: YieldXyzEnterYieldData?
  public let error: String?

  public init(data: YieldXyzEnterYieldData? = nil, error: String? = nil) {
    self.data = data
    self.error = error
  }
}

public struct YieldXyzEnterYieldData: Codable {
  public let rawResponse: YieldXyzEnterRawResponse

  public init(rawResponse: YieldXyzEnterRawResponse) {
    self.rawResponse = rawResponse
  }
}

public struct YieldXyzEnterRawResponse: Codable {
  public let id: String
  public let intent: YieldXyzActionIntent
  public let type: YieldXyzActionType
  public let yieldId: String
  public let address: String
  public let amount: String?
  public let amountRaw: String?
  public let amountUsd: String?
  public let transactions: [YieldXyzActionTransaction]
  public let executionPattern: YieldXyzActionExecutionPattern
  public let rawArguments: YieldXyzEnterArguments?
  public let createdAt: String
  public let completedAt: String?
  public let status: YieldXyzActionStatus

  public init(
    id: String,
    intent: YieldXyzActionIntent,
    type: YieldXyzActionType,
    yieldId: String,
    address: String,
    amount: String? = nil,
    amountRaw: String? = nil,
    amountUsd: String? = nil,
    transactions: [YieldXyzActionTransaction],
    executionPattern: YieldXyzActionExecutionPattern,
    rawArguments: YieldXyzEnterArguments? = nil,
    createdAt: String,
    completedAt: String? = nil,
    status: YieldXyzActionStatus
  ) {
    self.id = id
    self.intent = intent
    self.type = type
    self.yieldId = yieldId
    self.address = address
    self.amount = amount
    self.amountRaw = amountRaw
    self.amountUsd = amountUsd
    self.transactions = transactions
    self.executionPattern = executionPattern
    self.rawArguments = rawArguments
    self.createdAt = createdAt
    self.completedAt = completedAt
    self.status = status
  }
}

/// Yield action intent types
public enum YieldXyzActionIntent: String, YieldXyzUnknownTolerantEnum {
  case enter
  case manage
  case exit
  case unknown
  public static var unknownValue: YieldXyzActionIntent { .unknown }
}

/// Yield action types
public enum YieldXyzActionType: String, YieldXyzUnknownTolerantEnum {
  case STAKE
  case UNSTAKE
  case CLAIM_REWARDS
  case RESTAKE_REWARDS
  case WITHDRAW
  case WITHDRAW_ALL
  case RESTAKE
  case CLAIM_UNSTAKED
  case UNLOCK_LOCKED
  case STAKE_LOCKED
  case VOTE
  case REVOKE
  case VOTE_LOCKED
  case REVOTE
  case REBOND
  case MIGRATE
  case VERIFY_WITHDRAW_CREDENTIALS
  case DELEGATE
  case unknown
  public static var unknownValue: YieldXyzActionType { .unknown }
}

/// Yield action execution patterns
public enum YieldXyzActionExecutionPattern: String, YieldXyzUnknownTolerantEnum {
  case synchronous
  case asynchronous
  case batch
  case unknown
  public static var unknownValue: YieldXyzActionExecutionPattern { .unknown }
}

/// Yield action status
public enum YieldXyzActionStatus: String, YieldXyzUnknownTolerantEnum {
  case CANCELED
  case CREATED
  case WAITING_FOR_NEXT
  case PROCESSING
  case FAILED
  case SUCCESS
  case STALE
  case unknown
  public static var unknownValue: YieldXyzActionStatus { .unknown }
}

/// Yield action transaction
public struct YieldXyzActionTransaction: Codable {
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
  public let annotatedTransaction: [String: AnyCodable]?
  public let structuredTransaction: [String: AnyCodable]?
  public let stepIndex: Int
  public let description: String?
  public let error: String?
  public let gasEstimate: String?
  public let explorerUrl: String?
  public let isMessage: Bool?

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
    annotatedTransaction: [String: AnyCodable]? = nil,
    structuredTransaction: [String: AnyCodable]? = nil,
    stepIndex: Int,
    description: String? = nil,
    error: String? = nil,
    gasEstimate: String? = nil,
    explorerUrl: String? = nil,
    isMessage: Bool? = nil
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
    self.annotatedTransaction = annotatedTransaction
    self.structuredTransaction = structuredTransaction
    self.stepIndex = stepIndex
    self.description = description
    self.error = error
    self.gasEstimate = gasEstimate
    self.explorerUrl = explorerUrl
    self.isMessage = isMessage
  }

  private enum CodingKeys: String, CodingKey {
    case id, title, network, status, type, hash, createdAt, broadcastedAt, signedTransaction, unsignedTransaction
    case annotatedTransaction, structuredTransaction, stepIndex, description, error, gasEstimate, explorerUrl, isMessage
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
    self.annotatedTransaction = try container.decodeIfPresent([String: AnyCodable].self, forKey: .annotatedTransaction)
    self.structuredTransaction = try container.decodeIfPresent([String: AnyCodable].self, forKey: .structuredTransaction)
    self.stepIndex = try container.decode(Int.self, forKey: .stepIndex)
    self.description = try container.decodeIfPresent(String.self, forKey: .description)
    self.error = try container.decodeIfPresent(String.self, forKey: .error)
    self.gasEstimate = try container.decodeIfPresent(String.self, forKey: .gasEstimate)
    self.explorerUrl = try container.decodeIfPresent(String.self, forKey: .explorerUrl)
    self.isMessage = try container.decodeIfPresent(Bool.self, forKey: .isMessage)
  }
}

/// Yield action transaction status
public enum YieldXyzActionTransactionStatus: String, YieldXyzUnknownTolerantEnum {
  case NOT_FOUND
  case CREATED
  case BLOCKED
  case WAITING_FOR_SIGNATURE
  case SIGNED
  case BROADCASTED
  case PENDING
  case CONFIRMED
  case FAILED
  case SKIPPED
  case unknown
  public static var unknownValue: YieldXyzActionTransactionStatus { .unknown }
}

/// Yield action transaction type
public enum YieldXyzActionTransactionType: String, YieldXyzUnknownTolerantEnum {
  case SWAP
  case DEPOSIT
  case APPROVAL
  case STAKE
  case CLAIM_UNSTAKED
  case CLAIM_REWARDS
  case RESTAKE_REWARDS
  case UNSTAKE
  case SPLIT
  case MERGE
  case LOCK
  case UNLOCK
  case SUPPLY
  case BRIDGE
  case VOTE
  case REVOKE
  case RESTAKE
  case REBOND
  case WITHDRAW
  case WITHDRAW_ALL
  case CREATE_ACCOUNT
  case REVEAL
  case MIGRATE
  case DELEGATE
  case UNDELEGATE
  case UTXO_P_TO_C_IMPORT
  case UTXO_C_TO_P_IMPORT
  case WRAP
  case UNWRAP
  case UNFREEZE_LEGACY
  case UNFREEZE_LEGACY_BANDWIDTH
  case UNFREEZE_LEGACY_ENERGY
  case UNFREEZE_BANDWIDTH
  case UNFREEZE_ENERGY
  case FREEZE_BANDWIDTH
  case FREEZE_ENERGY
  case UNDELEGATE_BANDWIDTH
  case UNDELEGATE_ENERGY
  case P2P_NODE_REQUEST
  case CREATE_EIGENPOD
  case VERIFY_WITHDRAW_CREDENTIALS
  case START_CHECKPOINT
  case VERIFY_CHECKPOINT_PROOFS
  case QUEUE_WITHDRAWALS
  case COMPLETE_QUEUED_WITHDRAWALS
  case LUGANODES_PROVISION
  case LUGANODES_EXIT_REQUEST
  case INFSTONES_PROVISION
  case INFSTONES_EXIT_REQUEST
  case INFSTONES_CLAIM_REQUEST
  case unknown
  public static var unknownValue: YieldXyzActionTransactionType { .unknown }
}
