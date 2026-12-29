//
//  BorrowAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Borrowing through Yield.xyz: supply a token as collateral, and borrow another one against it. An
/// action has two parts, so the user can see what it does before anything is signed: `build` writes it,
/// and `sign` signs and sends it.
struct BorrowAPI: BorrowCalls {
  let connection: PortalConnection

  // MARK: - Reads

  func health() async throws -> YieldXyzBorrowHealthStatus {
    let portal = try await connection.portal()

    // docs:start borrow-health
    let health = try await portal.borrow.yieldxyz.getHealth().data
    // docs:end borrow-health

    return health
  }

  /// The lending protocols, each with the actions it offers.
  func integrations() async throws -> [YieldXyzBorrowIntegration] {
    let portal = try await connection.portal()

    // docs:start borrow-integrations
    let integrations = try await portal.borrow.yieldxyz.getIntegrations().data
    // docs:end borrow-integrations

    return integrations
  }

  /// One page of markets. `scope: .all` also lists the ones that aren't turned on for the project.
  func markets(_ place: BorrowPlace, offset: Int, limit: Int) async throws -> YieldXyzBorrowPage<YieldXyzBorrowMarket> {
    let portal = try await connection.portal()

    // docs:start borrow-markets
    let params = YieldXyzBorrowGetMarketsParams(
      offset: offset, limit: limit, integrationId: place.integrationID, network: place.chainID, scope: .all
    )
    let markets = try await portal.borrow.yieldxyz.getMarkets(params: params).data
    // docs:end borrow-markets

    return markets
  }

  func market(_ id: String) async throws -> YieldXyzBorrowMarket {
    let portal = try await connection.portal()

    // docs:start borrow-market
    let market = try await portal.borrow.yieldxyz.getMarket(marketId: id).data
    // docs:end borrow-market

    return market
  }

  /// What the wallet supplied and borrowed. A health factor of `nil` is unknown, never safe.
  func position(_ place: BorrowPlace) async throws -> YieldXyzBorrowPosition {
    let portal = try await connection.portal()
    let address = try await address(on: place.chainID)

    // docs:start borrow-positions
    let params = YieldXyzBorrowGetPositionsParams(integrationId: place.integrationID, network: place.chainID, address: address)
    let position = try await portal.borrow.yieldxyz.getPositions(params: params).data
    // docs:end borrow-positions

    return position
  }

  func liquidations(_ place: BorrowPlace) async throws -> YieldXyzBorrowPage<YieldXyzBorrowLiquidation> {
    let portal = try await connection.portal()
    let address = try await address(on: place.chainID)

    // docs:start borrow-liquidations
    let params = YieldXyzBorrowGetLiquidationsParams(limit: 10, integrationId: place.integrationID, network: place.chainID, address: address)
    let liquidations = try await portal.borrow.yieldxyz.getLiquidations(params: params).data
    // docs:end borrow-liquidations

    return liquidations
  }

  /// The actions that this wallet built, signed or not.
  func actions(on chainID: String) async throws -> YieldXyzBorrowPage<YieldXyzBorrowAction> {
    let portal = try await connection.portal()
    let address = try await address(on: chainID)

    // docs:start borrow-actions
    let actions = try await portal.borrow.yieldxyz.getActions(params: YieldXyzBorrowGetActionsParams(limit: 10, address: address)).data
    // docs:end borrow-actions

    return actions
  }

  // MARK: - Actions

  /// Writes an action and its transactions. Nothing is signed.
  func build(_ action: String, _ args: YieldXyzBorrowActionArguments, at place: BorrowPlace) async throws -> YieldXyzBorrowAction {
    let portal = try await connection.portal()
    let address = try await address(on: place.chainID)

    // docs:start borrow-build-action
    let params = YieldXyzBorrowCreateActionParams(
      integrationId: place.integrationID, action: YieldXyzBorrowActionType(rawValue: action), address: address, args: args
    )
    let built = try await portal.borrow.yieldxyz.createAction(params: params).data
    // docs:end borrow-build-action

    return built
  }

  /// An action that was built earlier.
  func action(_ id: String) async throws -> YieldXyzBorrowAction {
    let portal = try await connection.portal()

    // docs:start borrow-action
    let action = try await portal.borrow.yieldxyz.getAction(actionId: id).data
    // docs:end borrow-action

    return action
  }

  /// Signs and sends each transaction, and waits for it. An action that failed halfway goes on from
  /// there when it is signed again with the same `memory`, so no transaction is sent twice.
  func sign(_ action: YieldXyzBorrowAction, memory: ActionMemory) async throws -> YieldXyzBorrowExecutionResult {
    let portal = try await connection.portal()

    // docs:start borrow-sign-action
    let options = YieldXyzBorrowExecuteOptions(
      onProgress: { progress in
        guard progress.step == .confirming, let id = progress.transactionId, let hash = progress.broadcastHash else { return }
        memory.keep(hash: hash, of: id)
      },
      useIdempotencyKeys: memory.canUseIdempotencyKeys(for: action.transactions.map(\.id)),
      broadcastHashes: memory.hashes
    )
    do {
      return try await portal.borrow.yieldxyz.signAndSubmitAction(action, options: options)
    } catch let error as YieldXyzBorrowExecutionError {
      if let id = error.transactionId, error.reason == .userOperationFailed {
        memory.signAgain(id)
      } else if let id = error.transactionId, let hash = error.broadcastHash {
        memory.keep(hash: hash, of: id)
      }
      throw error
    }
    // docs:end borrow-sign-action
  }

  private func address(on chainID: String) async throws -> String {
    guard let address = try await connection.portal().getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }
    return address
  }
}

/// A lending protocol on one network, like Morpho on Monad.
struct BorrowPlace {
  let integrationID: String
  let chainID: String
}

protocol BorrowCalls {
  func health() async throws -> YieldXyzBorrowHealthStatus
  func integrations() async throws -> [YieldXyzBorrowIntegration]
  func markets(_ place: BorrowPlace, offset: Int, limit: Int) async throws -> YieldXyzBorrowPage<YieldXyzBorrowMarket>
  func market(_ id: String) async throws -> YieldXyzBorrowMarket
  func position(_ place: BorrowPlace) async throws -> YieldXyzBorrowPosition
  func liquidations(_ place: BorrowPlace) async throws -> YieldXyzBorrowPage<YieldXyzBorrowLiquidation>
  func actions(on chainID: String) async throws -> YieldXyzBorrowPage<YieldXyzBorrowAction>
  func build(_ action: String, _ args: YieldXyzBorrowActionArguments, at place: BorrowPlace) async throws -> YieldXyzBorrowAction
  func action(_ id: String) async throws -> YieldXyzBorrowAction
  func sign(_ action: YieldXyzBorrowAction, memory: ActionMemory) async throws -> YieldXyzBorrowExecutionResult
}
