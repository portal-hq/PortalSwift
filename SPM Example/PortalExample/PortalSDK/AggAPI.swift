//
//  AggAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Prediction markets, through Agg. Agg finds the best price for an outcome over many venues.
///
/// A trade with paper money is practice: Agg fills it, and nothing real is spent. The use cases that
/// trade use paper money. The ones that move real money are marked in the catalog.
struct AggAPI: AggCalls {
  let connection: PortalConnection

  // MARK: - The user

  /// Links the wallet to an Agg account. The wallet signs a message for it.
  func connect() async throws -> AggLink {
    let portal = try await connection.portal()

    // docs:start agg-connect
    let link = try await portal.predictionMarkets.agg.connect()
    // docs:end agg-connect

    return link
  }

  func isConnected() async throws -> Bool {
    let portal = try await connection.portal()

    // docs:start agg-is-connected
    let connected = try await portal.predictionMarkets.agg.isConnected()
    // docs:end agg-is-connected

    return connected
  }

  func link() async throws -> AggLinkStatus {
    let portal = try await connection.portal()

    // docs:start agg-get-link
    let link = try await portal.predictionMarkets.agg.getLink().data
    // docs:end agg-get-link

    return link
  }

  func unlink() async throws -> AggUnlink {
    let portal = try await connection.portal()

    // docs:start agg-delete-link
    let link = try await portal.predictionMarkets.agg.deleteLink().data
    // docs:end agg-delete-link

    return link
  }

  func user() async throws -> AggUserProfile {
    let portal = try await connection.portal()

    // docs:start agg-get-user
    let user = try await portal.predictionMarkets.agg.getUser().data
    // docs:end agg-get-user

    return user
  }

  /// Nothing while Agg still makes the addresses of a new user. Ask again after two seconds.
  func depositAddresses() async throws -> AggDepositAddresses.Ready? {
    let portal = try await connection.portal()

    // docs:start agg-deposit-addresses
    guard case let .ready(addresses) = try await portal.predictionMarkets.agg.getDepositAddresses().data else { return nil }
    // docs:end agg-deposit-addresses

    return addresses
  }

  func balances(_ mode: AggMode) async throws -> AggBalances {
    let portal = try await connection.portal()

    // docs:start agg-get-balances
    let balances = try await portal.predictionMarkets.agg.getBalances(sync: nil, mode: mode).data
    // docs:end agg-get-balances

    return balances
  }

  // MARK: - Markets

  /// The open events that are traded the most.
  func events() async throws -> [AggVenueEvent] {
    let portal = try await connection.portal()

    // docs:start agg-list-events
    let events = try await portal.predictionMarkets.agg.listEvents(
      params: AggListEventsParams(status: .open, sortBy: .volume24hr, sortDir: .desc, limit: 10)
    ).data.data
    // docs:end agg-list-events

    return events
  }

  func events(about text: String) async throws -> [AggVenueEvent] {
    let portal = try await connection.portal()

    // docs:start agg-search
    let results = try await portal.predictionMarkets.agg.search(params: AggSearchParams(q: text, type: .events, limit: 5)).data
    guard case let .events(events) = results else { return [] }
    // docs:end agg-search

    return events.data
  }

  /// The open markets of one venue, with the ones that are traded the most first.
  func markets(at venue: String) async throws -> [AggVenueMarket] {
    let portal = try await connection.portal()

    // docs:start agg-list-markets
    let markets = try await portal.predictionMarkets.agg.listMarkets(
      params: AggListMarketsParams(status: .open, venue: AggVenue(rawValue: venue), sortBy: .volume24hr, sortDir: .desc, limit: 10)
    ).data.data
    // docs:end agg-list-markets

    return markets
  }

  func orderbook(of outcomeID: String) async throws -> AggOutcomeOrderbook {
    let portal = try await connection.portal()

    // docs:start agg-orderbook
    let orderbook = try await portal.predictionMarkets.agg.getOutcomeOrderbook(outcomeId: outcomeID, depth: 5).data
    // docs:end agg-orderbook

    return orderbook
  }

  /// The price of each hour in the last seven days.
  func chart(of outcomeID: String) async throws -> AggChartBars {
    let portal = try await connection.portal()

    // docs:start agg-chart
    let now = Int(Date().timeIntervalSince1970 * 1000)
    let week = 7 * 24 * 60 * 60 * 1000
    let chart = try await portal.predictionMarkets.agg.getChartBars(
      params: AggChartParams(venueMarketOutcomeId: outcomeID, to: now, from: now - week, resolution: .oneHour)
    ).data
    // docs:end agg-chart

    return chart
  }

  // MARK: - Trading with paper money

  func quote(_ outcomeID: String, dollars: String, at venue: String) async throws -> AggQuote {
    let portal = try await connection.portal()

    // docs:start agg-quote
    let quote = try await portal.predictionMarkets.agg.createQuote(
      request: AggQuoteRequest(
        outcomeId: outcomeID,
        side: .buy,
        amount: dollars,
        slippageBps: Self.slippage,
        // Without this, Agg may spread the amount over venues, and a part can be less than a venue accepts.
        venues: [AggVenue(rawValue: venue)],
        mode: .paper
      )
    ).data
    guard quote.status == .ok, quote.warnings?.isEmpty != false else { throw AggError.quoteNotTradable(quote: quote) }
    // docs:end agg-quote

    return quote
  }

  func accept(_ quoteID: String) async throws -> AggFill {
    let portal = try await connection.portal()

    // docs:start agg-create-order
    let fill = try await portal.predictionMarkets.agg.createOrder(request: AggOrderRequest(quoteId: quoteID, mode: .paper)).data
    // docs:end agg-create-order

    return fill
  }

  /// How far the trade of an accepted quote is. It is done when `terminal` is true.
  func progress(of quoteID: String) async throws -> AggExecutionStatus {
    let portal = try await connection.portal()

    // docs:start agg-get-order
    let status = try await portal.predictionMarkets.agg.getOrder(quoteId: quoteID, mode: .paper).data
    // docs:end agg-get-order

    return status
  }

  /// Asks for a quote, accepts it, and waits until the trade is done.
  func buy(_ outcomeID: String, dollars: String, at venue: String) async throws -> AggTradeResult {
    let portal = try await connection.portal()

    // docs:start agg-buy
    let trade = try await portal.predictionMarkets.agg.buy(
      params: AggBuyParams(
        outcomeId: outcomeID,
        amount: dollars,
        slippageBps: Self.slippage,
        venues: [AggVenue(rawValue: venue)],
        mode: .paper
      )
    )
    // docs:end agg-buy

    return trade
  }

  func sell(_ outcomeID: String, shares: String) async throws -> AggTradeResult {
    let portal = try await connection.portal()

    // docs:start agg-sell
    let trade = try await portal.predictionMarkets.agg.sell(
      params: AggSellParams(outcomeId: outcomeID, shares: shares, slippageBps: Self.slippage, mode: .paper)
    )
    // docs:end agg-sell

    return trade
  }

  func positions() async throws -> [AggPosition] {
    let portal = try await connection.portal()

    // docs:start agg-list-positions
    let positions = try await portal.predictionMarkets.agg.listPositions(params: AggListPositionsParams(mode: .paper)).data.data
    // docs:end agg-list-positions

    return positions
  }

  func orders() async throws -> [AggOrder] {
    let portal = try await connection.portal()

    // docs:start agg-list-orders
    let orders = try await portal.predictionMarkets.agg.listOrders(params: AggListOrdersParams(mode: .paper, limit: 5)).data.data
    // docs:end agg-list-orders

    return orders
  }

  // MARK: - Moving real money

  /// Sends USDC from the wallet to the user's deposit address at Agg.
  func deposit(_ dollars: String, from chainID: String) async throws -> AggDepositResult {
    let portal = try await connection.portal()

    // docs:start agg-deposit
    let deposit = try await portal.predictionMarkets.agg.deposit(
      params: AggDepositParams(chainId: chainID, token: "USDC", amount: dollars)
    )
    // docs:end agg-deposit

    return deposit
  }

  /// What would arrive in the wallet. Nothing is withdrawn.
  func previewWithdrawal(_ dollars: String, to chainID: String) async throws -> AggWithdrawalPreview {
    let portal = try await connection.portal()

    // docs:start agg-preview-withdrawal
    let amount = try TokenAmount.smallestUnits(dollars, decimals: 6)
    let preview = try await portal.predictionMarkets.agg.previewWithdrawal(
      request: AggWithdrawalRequest(tokenSymbol: .usdc, destinationChainId: chainID, amountRaw: amount)
    ).data
    // docs:end agg-preview-withdrawal

    return preview
  }

  /// Sends USDC from Agg to the wallet, and waits until it arrives.
  func withdraw(_ dollars: String, to chainID: String) async throws -> AggWithdrawal {
    let portal = try await connection.portal()

    // docs:start agg-withdraw
    let withdrawal = try await portal.predictionMarkets.agg.withdraw(
      params: AggWithdrawParams(amount: dollars, tokenSymbol: .usdc, destinationChainId: chainID)
    )
    // docs:end agg-withdraw

    return withdrawal
  }

  /// How much of the user's USDC can arrive on a network.
  func withdrawable(to chainID: String) async throws -> AggWithdrawableQuote {
    let portal = try await connection.portal()

    // docs:start agg-withdrawable
    let quote = try await portal.predictionMarkets.agg.quoteWithdrawable(
      request: AggWithdrawableQuoteRequest(tokenSymbol: .usdc, destinationChainId: chainID)
    ).data
    // docs:end agg-withdrawable

    return quote
  }

  /// Turns the outcomes that came true into money. The list is empty if there are none.
  func redeemAll() async throws -> [AggRedeemResult.OutcomeResult] {
    let portal = try await connection.portal()

    // docs:start agg-redeem-all
    let results = try await portal.predictionMarkets.agg.redeemAll().flatMap(\.results)
    // docs:end agg-redeem-all

    return results
  }

  // MARK: - Limit orders, with real money

  /// Offers to buy shares at a price. The offer stays open until somebody takes it, or you cancel it.
  func placeLimitOrder(_ offer: LimitOffer) async throws -> AggLimitOrder {
    let portal = try await connection.portal()

    // docs:start agg-limit-order
    let order = try await portal.predictionMarkets.agg.placeLimitOrder(
      params: AggPlaceLimitOrderParams(
        venue: offer.venue,
        venueMarketOutcomeId: offer.outcomeID,
        side: .buy,
        price: offer.price,
        shares: offer.shares,
        postOnly: true
      )
    )
    // docs:end agg-limit-order

    return order
  }

  func cancel(_ orderID: String) async throws -> AggCancelResult {
    let portal = try await connection.portal()

    // docs:start agg-cancel-order
    let result = try await portal.predictionMarkets.agg.cancelOrder(request: AggCancelOrderRequest(orderId: orderID)).data
    // docs:end agg-cancel-order

    return result
  }

  func openLimitOrders() async throws -> [AggOrder] {
    let portal = try await connection.portal()

    // docs:start agg-open-orders
    let open: Set<AggOrderStatus> = [
      .pending, .signing, .pendingBridge, .submitting, .submitted, .open, .partiallyFilledOpen
    ]
    let orders = try await portal.predictionMarkets.agg.listOrders(params: AggListOrdersParams(orderType: .limit, limit: 50)).data.data
      .filter { open.contains($0.status) }
    // docs:end agg-open-orders

    return orders
  }

  /// A trade may cost this much more than its quote. 100 is 1 percent.
  private static let slippage = 100
}

/// An offer to buy shares of an outcome.
struct LimitOffer: Equatable {
  let venue: AggVenue
  let outcomeID: String
  /// In dollars, between 0 and 1.
  let price: String
  let shares: String
}

protocol AggCalls {
  func connect() async throws -> AggLink
  func isConnected() async throws -> Bool
  func link() async throws -> AggLinkStatus
  func unlink() async throws -> AggUnlink
  func user() async throws -> AggUserProfile
  func depositAddresses() async throws -> AggDepositAddresses.Ready?
  func balances(_ mode: AggMode) async throws -> AggBalances
  func events() async throws -> [AggVenueEvent]
  func events(about text: String) async throws -> [AggVenueEvent]
  func markets(at venue: String) async throws -> [AggVenueMarket]
  func orderbook(of outcomeID: String) async throws -> AggOutcomeOrderbook
  func chart(of outcomeID: String) async throws -> AggChartBars
  func quote(_ outcomeID: String, dollars: String, at venue: String) async throws -> AggQuote
  func accept(_ quoteID: String) async throws -> AggFill
  func progress(of quoteID: String) async throws -> AggExecutionStatus
  func buy(_ outcomeID: String, dollars: String, at venue: String) async throws -> AggTradeResult
  func sell(_ outcomeID: String, shares: String) async throws -> AggTradeResult
  func positions() async throws -> [AggPosition]
  func orders() async throws -> [AggOrder]
  func deposit(_ dollars: String, from chainID: String) async throws -> AggDepositResult
  func previewWithdrawal(_ dollars: String, to chainID: String) async throws -> AggWithdrawalPreview
  func withdraw(_ dollars: String, to chainID: String) async throws -> AggWithdrawal
  func withdrawable(to chainID: String) async throws -> AggWithdrawableQuote
  func redeemAll() async throws -> [AggRedeemResult.OutcomeResult]
  func placeLimitOrder(_ offer: LimitOffer) async throws -> AggLimitOrder
  func cancel(_ orderID: String) async throws -> AggCancelResult
  func openLimitOrders() async throws -> [AggOrder]
}

enum AggProblem: LocalizedError {
  case notLinked
  case nothingToTrade
  case ordersStillOpen(Int)
  case nothingToWithdraw
  case noQuietOutcome(venue: String)
  case notCancelled(String, underlying: Error)

  var errorDescription: String? {
    switch self {
    case .notLinked: "The wallet isn't linked to an Agg account. Run Connect first"
    case .nothingToTrade: "None of the events has an open market"
    case let .ordersStillOpen(count): "\(count) limit orders are open and hold money. Run Cancel open limit orders first"
    case .nothingToWithdraw: "Agg can't send any USDC to this network"
    case let .noQuietOutcome(venue): "Every outcome on \(venue) is offered for a cent already, so the test order could be taken"
    case let .notCancelled(order, underlying): "Order \(order) may still be open. Cancelling it failed: \(underlying.localizedDescription)"
    }
  }
}
