//
//  ScanEVMResponse.swift
//  PortalSwift
//
//  Created by Ahmed Ragab
//

import AnyCodable
import Foundation

// MARK: - ScanEVMResponse

public struct ScanEVMResponse: Codable {
  public let data: ScanEVMData?
  public let error: String?
}

public struct ScanEVMData: Codable {
  public let rawResponse: ScanEVMRawResponse
}

public struct ScanEVMRawResponse: Codable {
  public let success: Bool
  public let data: ScanEVMRiskData?
  public let error: String?
  public let version: String?
  public let service: String?
}

public struct ScanEVMRiskData: Codable {
  public let assessmentId: String?
  public let assessmentTimestamp: String?
  public let recommendation: String
  public let findings: [ScanEVMFinding]?
  public let balanceChanges: [String: [ScanEVMBalanceChange]]?
  public let parsedActions: ScanEVMParsedActions?
  public let blockNumber: Int?
  public let trace: [ScanEVMTrace]?
  public let riIds: [String]?
  public let assessmentPolicyId: String?
  public let assessmentPolicyName: String?
}

// MARK: - EVM-Specific Types

public struct ScanEVMFinding: Codable {
  public let typeId: String
  public let title: String
  public let description: String
  public let details: String?
  public let severity: String
  public let relatedAssets: [ScanEVMAsset]?
}

public struct ScanEVMAsset: Codable {
  public let chain: String
  public let evmChainId: String?
  public let address: String
  public let type: String
  public let involvementTypes: [String]
  public let alias: String?
  public let tag: String
}

public struct ScanEVMBalanceChange: Codable {
  public let changeType: String
  public let tokenSymbol: String
  public let tokenAddress: String?
  public let usdValue: String?
  public let amount: String
  public let chain: String
  public let evmChainId: String?
}

public struct ScanEVMParsedActions: Codable {
  public let ethValues: [ScanEVMParsedActionItem]?
  public let tokenValues: [ScanEVMParsedActionItem]?
  public let nftValues: [ScanEVMParsedActionItem]?
  public let approval: [ScanEVMApprovalItem]?
  public let approve: [ScanEVMApproveItem]?

  private enum CodingKeys: String, CodingKey {
    case ethValues, tokenValues, nftValues, approval
    case approve = "Approve"
  }
}

public struct ScanEVMApproveItem: Codable {
  public let from: String?
  public let to: String?
}

public struct ScanEVMParsedActionItem: Codable {
  public let amountInUsd: Double?
  public let amount: Double?
  public let from: String?
  public let to: String?
  public let decimals: Int?
  /// The amount in the token's base units, as Hypernative's JSON number. Above 2^53 it may have been
  /// rounded; `decimalValueExact` carries the exact amount when Hypernative sends it.
  public let decimalValue: Double?
  public let callIndex: Int?
  public let price: Double?
  public let priceSource: String?
  /// The exact `decimalValue` as a string, when Hypernative sends it.
  public let decimalValueExact: String?
}

public struct ScanEVMApprovalItem: Codable {
  public let tokenName: String?
  public let tokenSymbol: String?
  public let tokenAddress: String?
  public let tokenTotalSupply: Double?
  public let tokenMarketCap: Double?
  public let tokenTotalVolume: Double?
  public let amountInUsd: Double?
  public let amount: Double?
  public let amountAfterDecimals: Double?
  /// The NFT's token ID, as a number or a string. A number above 2^53 may have been rounded.
  public let tokenId: ScanTraceValue?
  public let owner: String?
  public let spender: String?
  public let isNft: Bool?
  public let priceSource: String?
  public let logIndex: Int?
  public let action: String?
}

public struct ScanEVMTrace: Codable {
  public let from: String
  public let to: String
  public let funcId: String?
  public let callType: String?
  public let value: ScanTraceValue?
  public let traceAddress: [Int]?
  public let status: Bool?
  public let callInput: String?
  public let extraInfo: [String: AnyCodable]?
  /// The exact value as a string, when Hypernative sends it.
  public let valueExact: String?
}

/// A trace's `value` or an approval's `tokenId` on an EVM or EIP-712 scan, as a string or a number.
///
/// A number may have been rounded; `valueExact` on the trace carries the exact amount when
/// Hypernative sends it.
public enum ScanTraceValue: Codable, Equatable {
  case string(String)
  case number(Double)

  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    if let stringValue = try? container.decode(String.self) {
      self = .string(stringValue)
    } else if let numberValue = try? container.decode(Double.self) {
      self = .number(numberValue)
    } else {
      self = .string("")
    }
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .string(let value): try container.encode(value)
    case .number(let value): try container.encode(value)
    }
  }
}
