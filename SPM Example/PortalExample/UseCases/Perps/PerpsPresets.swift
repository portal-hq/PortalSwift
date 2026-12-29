//
//  PerpsPresets.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Ready-made Perps actions, each one as small as the venue allows. They are filled in from the market
/// and from what the user has there.
struct PerpsPresets {
  /// USDC on Arbitrum, the only token that Hyperliquid's bridge takes.
  static let arbitrumUSDC = YieldXyzPerpsTokenIdentifier(
    network: "eip155:42161", address: "0xaf88d065e77c8cC2239327C5EDb3A432268e5831"
  )

  let perps: PerpsCalls

  func load(at providerID: String) async throws -> [ActionPreset] {
    let markets = try await perps.markets(at: providerID, limit: 100).items
    // A user who never deposited has no account there yet, so these three can fail.
    let available = try? await perps.balance(at: providerID).availableBalance
    let positions = await (try? perps.positions(at: providerID)) ?? []
    let orders = await (try? perps.orders(at: providerID)) ?? []

    var presets = [preset("Deposit 5 USDC from Arbitrum", .fund, .init(amount: "5", fromToken: Self.arbitrumUSDC, fundingMethod: .bridge2))]
    if let market = markets.first(where: { $0.baseAsset.symbol == "BTC" }) ?? markets.first {
      presets += trades(on: market, positions.first { $0.marketId == market.id })
    }
    let withdrawable = available.map { floor($0 * 100) / 100 }.flatMap { $0 > 1 ? String(format: "%.2f", $0) : nil } ?? "2"
    presets.append(preset("Withdraw \(withdrawable) USDC, minus a fee of 1", .withdraw, .init(amount: withdrawable)))
    // What Yield.xyz offers for each open position and order.
    presets += (positions.flatMap(\.pendingActions) + orders.flatMap(\.pendingActions)).map { preset($0.label, $0.type, $0.args) }
    return presets
  }

  private func trades(on market: YieldXyzPerpsMarket, _ position: YieldXyzPerpsPosition?) -> [ActionPreset] {
    let symbol = market.baseAsset.symbol
    let order = YieldXyzPerpsActionArgs(marketId: market.id, side: .long, amount: "4", leverage: 3, marginMode: .isolated)
    var farOrder = order
    farOrder.limitPrice = Self.rounded(market.markPrice / 2)
    return [
      preset("Set \(symbol) leverage to 3", .updateLeverage, .init(marketId: market.id, leverage: 3, marginMode: .isolated)),
      preset("Order \(symbol) at half its price", .open, farOrder),
      preset("Buy \(symbol) with 4 USDC at 3x", .open, order),
      preset("Close the \(symbol) position", .close, .init(marketId: market.id))
    ] + (position.map { [protection(of: $0, symbol)] } ?? [])
  }

  /// Prices that close the position by themselves. Both are far from the market, so a test doesn't
  /// reach them, and the lower one is still before the liquidation.
  private func protection(of position: YieldXyzPerpsPosition, _ symbol: String) -> ActionPreset {
    let isLong = position.side == .long
    let liquidation = position.liquidationPrice > 0 ? position.liquidationPrice : position.markPrice * (isLong ? 0.6 : 1.4)
    return preset("Protect the \(symbol) position", .setTpAndSl, .init(
      marketId: position.marketId,
      stopLossPrice: Self.rounded((position.markPrice + liquidation) / 2),
      takeProfitPrice: Self.rounded(position.markPrice * (isLong ? 1.5 : 0.6))
    ))
  }

  private func preset(_ title: String, _ action: YieldXyzPerpsActionType, _ args: YieldXyzPerpsActionArgs) -> ActionPreset {
    ActionPreset(title, action: action.rawValue, args: args)
  }

  /// Hyperliquid takes a price with at most five digits that count, like 61234 or 0.012345.
  static func rounded(_ price: Double) -> Double {
    guard price > 0 else { return price }
    return Double(String(format: "%.4e", price)) ?? price
  }
}
