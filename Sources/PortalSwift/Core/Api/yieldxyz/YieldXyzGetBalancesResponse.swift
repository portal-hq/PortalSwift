//
//  YieldXyzGetBalancesResponse.swift
//  PortalSwift
//
//  Created by Ahmed Ragab on 20/10/2025.
//

import AnyCodable
import Foundation

/// Response from getting yield balances
public struct YieldXyzGetBalancesResponse: Codable {
  public let data: YieldXyzGetBalancesData?
  public let metadata: YieldXyzGetBalancesMetadata?
  public let error: String?

  public init(data: YieldXyzGetBalancesData? = nil, metadata: YieldXyzGetBalancesMetadata? = nil, error: String? = nil) {
    self.data = data
    self.metadata = metadata
    self.error = error
  }
}

public struct YieldXyzGetBalancesData: Codable {
  public let rawResponse: YieldXyzGetBalancesRawResponse

  public init(rawResponse: YieldXyzGetBalancesRawResponse) {
    self.rawResponse = rawResponse
  }
}

public struct YieldXyzGetBalancesRawResponse: Codable {
  public let items: [YieldXyzGetBalancesItem]
  public let errors: [YieldXyzBalanceError]

  public init(items: [YieldXyzGetBalancesItem], errors: [YieldXyzBalanceError] = []) {
    self.items = items
    self.errors = errors
  }
}

/// A yield whose balance could not be read.
public struct YieldXyzBalanceError: Codable {
  public let yieldId: String?
  public let error: String?

  public init(yieldId: String? = nil, error: String? = nil) {
    self.yieldId = yieldId
    self.error = error
  }
}

public struct YieldXyzGetBalancesItem: Codable {
  public let yieldId: String
  public let balances: [YieldXyzBalance]
  public let rewardRate: YieldXyzRewardRate?
  public let outputTokenBalance: YieldXyzBalance?

  public init(
    yieldId: String,
    balances: [YieldXyzBalance],
    rewardRate: YieldXyzRewardRate? = nil,
    outputTokenBalance: YieldXyzBalance? = nil
  ) {
    self.yieldId = yieldId
    self.balances = balances
    self.rewardRate = rewardRate
    self.outputTokenBalance = outputTokenBalance
  }
}

public struct YieldXyzBalance: Codable {
  public let address: String
  public let amount: String
  public let amountRaw: String
  public let type: String
  public let token: YieldXyzBalanceToken
  public let pendingActions: [YieldXyzBalancePendingAction]
  public let amountUsd: String?
  public let isEarning: Bool?
  public let feeConfigurationId: String?
  public let priceRange: [String: AnyCodable]?
  public let tokenId: String?
  public let shareAmount: String?
  public let shareAmountRaw: String?
  public let shareToken: YieldXyzBalanceToken?

  public init(
    address: String,
    amount: String,
    amountRaw: String,
    type: String,
    token: YieldXyzBalanceToken,
    pendingActions: [YieldXyzBalancePendingAction] = [],
    amountUsd: String? = nil,
    isEarning: Bool? = nil,
    feeConfigurationId: String? = nil,
    priceRange: [String: AnyCodable]? = nil,
    tokenId: String? = nil,
    shareAmount: String? = nil,
    shareAmountRaw: String? = nil,
    shareToken: YieldXyzBalanceToken? = nil
  ) {
    self.address = address
    self.amount = amount
    self.amountRaw = amountRaw
    self.type = type
    self.token = token
    self.pendingActions = pendingActions
    self.amountUsd = amountUsd
    self.isEarning = isEarning
    self.feeConfigurationId = feeConfigurationId
    self.priceRange = priceRange
    self.tokenId = tokenId
    self.shareAmount = shareAmount
    self.shareAmountRaw = shareAmountRaw
    self.shareToken = shareToken
  }
}

public struct YieldXyzBalanceToken: Codable {
  /// The token's contract address; `nil` for a native token.
  public let address: String?
  public let symbol: String
  public let name: String
  public let decimals: Int?
  public let logoURI: String?
  public let network: String?
  public let isPoints: Bool?
  public let coinGeckoId: String?

  public init(
    address: String? = nil,
    symbol: String,
    name: String,
    decimals: Int? = nil,
    logoURI: String? = nil,
    network: String? = nil,
    isPoints: Bool? = nil,
    coinGeckoId: String? = nil
  ) {
    self.address = address
    self.symbol = symbol
    self.name = name
    self.decimals = decimals
    self.logoURI = logoURI
    self.network = network
    self.isPoints = isPoints
    self.coinGeckoId = coinGeckoId
  }
}

public struct YieldXyzBalancePendingAction: Codable {
  public let intent: YieldXyzActionIntent
  public let type: YieldXyzActionType
  public let passthrough: String
  public let arguments: YieldXyzArgument?
}

public struct YieldXyzGetBalancesMetadata: Codable {
  public let clientId: String?

  public init(clientId: String? = nil) {
    self.clientId = clientId
  }
}
