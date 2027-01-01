//
//  PerpsAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Perpetual futures through Yield.xyz. There is no testnet: reading is free, and an action moves real
/// money. An action has two parts, so the user can see what it does before anything is signed: `build`
/// writes it, and `sign` signs and sends it.
struct PerpsAPI: PerpsCalls {
  let connection: PortalConnection

  // MARK: - Reads

  /// The venues that a client can trade on.
  func providers() async throws -> [YieldXyzPerpsProvider] {
    let portal = try await connection.portal()

    // docs:start perps-providers
    let providers = try await portal.perps.yieldxyz.getProviders().data
    // docs:end perps-providers

    return providers
  }

  /// The most traded markets first.
  func markets(at providerID: String, limit: Int) async throws -> YieldXyzPerpsPage<YieldXyzPerpsMarket> {
    let portal = try await connection.portal()

    // docs:start perps-markets
    let params = YieldXyzPerpsGetMarketsParams(limit: limit, providerId: providerID, sortBy: .volume24h, order: .desc)
    let markets = try await portal.perps.yieldxyz.getMarkets(params: params).data
    // docs:end perps-markets

    return markets
  }

  /// The price of a market in the last 24 hours.
  func candles(of marketID: String) async throws -> YieldXyzPerpsCandles {
    let portal = try await connection.portal()

    // docs:start perps-candles
    let yesterday = Int64(Date().addingTimeInterval(-86400).timeIntervalSince1970 * 1000)
    let params = YieldXyzPerpsGetMarketCandlesParams(interval: .oneHour, from: yesterday)
    let candles = try await portal.perps.yieldxyz.getMarketCandles(marketId: marketID, params: params).data
    // docs:end perps-candles

    return candles
  }

  func positions(at providerID: String) async throws -> [YieldXyzPerpsPosition] {
    let portal = try await connection.portal()

    // docs:start perps-positions
    let positions = try await portal.perps.yieldxyz.getPositions(params: YieldXyzPerpsPortfolioParams(providerId: providerID)).data
    // docs:end perps-positions

    return positions
  }

  func orders(at providerID: String) async throws -> [YieldXyzPerpsOrder] {
    let portal = try await connection.portal()

    // docs:start perps-orders
    let orders = try await portal.perps.yieldxyz.getOrders(params: YieldXyzPerpsPortfolioParams(providerId: providerID)).data
    // docs:end perps-orders

    return orders
  }

  func balance(at providerID: String) async throws -> YieldXyzPerpsBalance {
    let portal = try await connection.portal()

    // docs:start perps-balances
    let balance = try await portal.perps.yieldxyz.getBalances(params: YieldXyzPerpsBalancesParams(providerId: providerID)).data
    // docs:end perps-balances

    return balance
  }

  func activity(at providerID: String) async throws -> YieldXyzPerpsPage<YieldXyzPerpsActivityItem> {
    let portal = try await connection.portal()

    // docs:start perps-activity
    let params = YieldXyzPerpsGetActivityParams(limit: 10, providerId: providerID)
    let activity = try await portal.perps.yieldxyz.getActivity(params: params).data
    // docs:end perps-activity

    return activity
  }

  func events(at providerID: String) async throws -> YieldXyzPerpsPage<YieldXyzPerpsEvent> {
    let portal = try await connection.portal()

    // docs:start perps-events
    let params = YieldXyzPerpsGetEventsParams(limit: 10, providerId: providerID)
    let events = try await portal.perps.yieldxyz.getEvents(params: params).data
    // docs:end perps-events

    return events
  }

  func health() async throws -> (service: YieldXyzPerpsHealth, venues: YieldXyzPerpsProvidersHealth) {
    let portal = try await connection.portal()

    // docs:start perps-health
    let service = try await portal.perps.yieldxyz.getHealth().data
    let venues = try await portal.perps.yieldxyz.getProvidersHealth().data
    // docs:end perps-health

    return (service, venues)
  }

  // MARK: - Actions

  /// Writes an action and its transactions. Nothing is signed.
  func build(_ action: String, _ args: YieldXyzPerpsActionArgs, at providerID: String) async throws -> YieldXyzPerpsAction {
    let portal = try await connection.portal()

    // docs:start perps-build-action
    let params = YieldXyzPerpsCreateActionParams(providerId: providerID, action: YieldXyzPerpsActionType(rawValue: action), args: args)
    let built = try await portal.perps.yieldxyz.createAction(params: params).data
    // docs:end perps-build-action

    return built
  }

  /// An action that was built earlier.
  func action(_ id: String) async throws -> YieldXyzPerpsAction {
    let portal = try await connection.portal()

    // docs:start perps-action
    let action = try await portal.perps.yieldxyz.getAction(actionId: id).data
    // docs:end perps-action

    return action
  }

  /// Signs and sends each transaction, and waits for the venue. An action that failed halfway goes on
  /// from there when it is signed again with the same `memory`, so no transaction is sent twice.
  func sign(_ action: YieldXyzPerpsAction, memory: ActionMemory) async throws -> YieldXyzPerpsExecutionResult {
    let portal = try await connection.portal()

    // docs:start perps-sign-action
    let options = YieldXyzPerpsExecuteOptions(
      onProgress: { progress in
        guard progress.step == .confirming, let id = progress.transactionId, let hash = progress.transactionHash else { return }
        memory.keep(hash: hash, of: id)
      },
      broadcastHashes: memory.hashes
    )
    do {
      return try await portal.perps.yieldxyz.signAndSubmitAction(action, options: options)
    } catch let error as YieldXyzPerpsExecutionError {
      if let id = error.transactionId, let hash = error.broadcastHash { memory.keep(hash: hash, of: id) }
      throw error
    }
    // docs:end perps-sign-action
  }
}

protocol PerpsCalls {
  func providers() async throws -> [YieldXyzPerpsProvider]
  func markets(at providerID: String, limit: Int) async throws -> YieldXyzPerpsPage<YieldXyzPerpsMarket>
  func candles(of marketID: String) async throws -> YieldXyzPerpsCandles
  func positions(at providerID: String) async throws -> [YieldXyzPerpsPosition]
  func orders(at providerID: String) async throws -> [YieldXyzPerpsOrder]
  func balance(at providerID: String) async throws -> YieldXyzPerpsBalance
  func activity(at providerID: String) async throws -> YieldXyzPerpsPage<YieldXyzPerpsActivityItem>
  func events(at providerID: String) async throws -> YieldXyzPerpsPage<YieldXyzPerpsEvent>
  func health() async throws -> (service: YieldXyzPerpsHealth, venues: YieldXyzPerpsProvidersHealth)
  func build(_ action: String, _ args: YieldXyzPerpsActionArgs, at providerID: String) async throws -> YieldXyzPerpsAction
  func action(_ id: String) async throws -> YieldXyzPerpsAction
  func sign(_ action: YieldXyzPerpsAction, memory: ActionMemory) async throws -> YieldXyzPerpsExecutionResult
}
