//
//  BorrowPresets.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Ready-made Borrow actions on one market, from supplying to taking everything back.
struct BorrowPresets {
  static let collateral = "WMON"
  static let loan = "USDC"
  /// Portal tested the feature with these amounts.
  private static let supplied = "30"
  private static let borrowed = "0.2"

  let borrow: BorrowCalls

  func load(at place: BorrowPlace) async throws -> [ActionPreset] {
    let market = try await borrow.findMarket(Self.collateral, Self.loan, at: place)
    let offered = try await borrow.integrations().first { $0.id == place.integrationID }?.actions.map(\.id)
    let position = try await borrow.position(place)
    let supplied = position.supplyBalances.first { $0.marketId == market.id && Double($0.balance) ?? 0 > 0 }?.balance ?? Self.supplied

    let all: [(String, YieldXyzBorrowActionType, YieldXyzBorrowActionArguments)] = [
      ("Supply \(Self.supplied) \(Self.collateral)", .supply, .init(marketId: market.id, amount: Self.supplied)),
      ("Borrow \(Self.borrowed) \(Self.loan)", .borrow, .init(marketId: market.id, amount: Self.borrowed)),
      (
        "Supply and borrow in one action", .supplyAndBorrow,
        .init(marketId: market.id, collateralAmount: Self.supplied, borrowAmount: Self.borrowed)
      ),
      ("Repay all \(Self.loan)", .repay, .init(marketId: market.id, repayAll: true)),
      ("Withdraw \(supplied) \(Self.collateral)", .withdraw, .init(marketId: market.id, amount: supplied))
    ]
    // What Yield.xyz offers for each balance.
    let pending = position.supplyBalances.flatMap(\.pendingActions) + position.debtBalances.flatMap(\.pendingActions)
    return all.filter { offered?.contains($0.1) ?? true }.map { ActionPreset($0.0, action: $0.1.rawValue, args: $0.2) }
      + pending.map { ActionPreset($0.label, action: $0.type.rawValue, args: $0.args) }
  }
}
