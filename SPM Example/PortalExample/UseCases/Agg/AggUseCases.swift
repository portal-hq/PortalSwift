//
//  AggUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

func aggUseCases(_ agg: AggCalls, wait: @escaping (Double) async throws -> Void = pause) -> [UseCase] {
  [
    SingleCall("agg.connect") { _ in try await agg.connect() },
    SingleCall("agg.isConnected") { _ in try await ["connected": agg.isConnected()] },
    SingleCall("agg.getLink") { _ in
      guard case let .linked(link) = try await agg.link() else { throw AggProblem.notLinked }
      return link
    },
    SingleCall("agg.deleteLink") { _ in try await agg.unlink() },
    SingleCall("agg.getUser") { _ in try await agg.user() },
    AggDepositAddressesUseCase(agg: agg, pause: wait),
    SingleCall("agg.getBalances") { _ in try await ["live": agg.balances(.live), "paper": agg.balances(.paper)] },
    SingleCall("agg.listEvents") { _ in try await AggEventList(events: agg.events()) },
    SingleCall("agg.search") { run in try await ["events": agg.events(about: run.input("text"))] },
    SingleCall("agg.getOutcomeOrderbook") { run in try await agg.orderbook(of: run.input("outcomeId")) },
    AggChartUseCase(agg: agg, pause: wait),
    SingleCall("agg.paperQuote") { run in try await agg.quote(run.input("outcomeId"), dollars: run.input("amount"), at: run.input("venue")) },
    FillAggQuote(agg: agg, pause: wait),
    SingleCall("agg.buy") { run in
      let outcome = try run.input("outcomeId")
      return try await AggTrade(outcomeId: outcome, agg.buy(outcome, dollars: run.input("amount"), at: run.input("venue")))
    },
    SingleCall("agg.sell") { run in
      let outcome = try run.input("outcomeId")
      return try await AggTrade(outcomeId: outcome, agg.sell(outcome, shares: run.input("shares")))
    },
    SingleCall("agg.listPositions") { _ in try await ["positions": agg.positions()] },
    SingleCall("agg.listOrders") { _ in try await ["orders": agg.orders()] },
    SingleCall("agg.previewWithdrawal") { run in
      try await agg.previewWithdrawal(run.input("amount"), to: run.input("network"))
    },
    SingleCall("agg.deposit") { run in try await agg.deposit(run.input("amount"), from: run.input("network")) },
    SingleCall("agg.withdraw") { run in try await agg.withdraw(run.input("amount"), to: run.input("network")) },
    WithdrawAllFromAgg(agg: agg),
    SingleCall("agg.redeemAll") { _ in try await ["results": agg.redeemAll()] },
    AggLimitOrderRoundTrip(agg: agg, pause: wait),
    CancelAggLimitOrders(agg: agg)
  ]
}

func pause(_ seconds: Double) async throws {
  try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
}

/// The events, and an open outcome of one of them. The use cases that trade take that outcome.
struct AggEventList {
  struct Picked {
    let event: String
    let question: String
    let outcome: String
    let venue: String
    let outcomeId: String
  }

  let picked: Picked
  let events: [AggVenueEvent]

  init(events: [AggVenueEvent]) throws {
    for event in events {
      guard let market = event.venueMarkets?.first(where: { $0.status == .open && !$0.venueMarketOutcomes.isEmpty }) else { continue }
      let outcome = market.venueMarketOutcomes[0]
      picked = Picked(
        event: event.title, question: market.question, outcome: outcome.label, venue: market.venue.rawValue, outcomeId: outcome.id
      )
      self.events = events
      return
    }
    throw AggProblem.nothingToTrade
  }
}

/// A finished trade, with what you need to sell the shares again.
struct AggTrade {
  let outcomeId: String
  let shares: String
  let quote: AggQuote
  let status: AggExecutionStatus

  init(outcomeId: String, _ trade: AggTradeResult) {
    self.outcomeId = outcomeId
    // Agg counts shares in millionths.
    let units = trade.status.orders.compactMap { $0.actualSharesRaw.flatMap { Decimal(string: $0) } }.reduce(0, +)
    shares = TokenAmount.amount(ofUnits: units, decimals: 6)
    quote = trade.quote
    status = trade.status
  }
}

struct AggDepositAddressesUseCase: UseCase {
  let id = "agg.getDepositAddresses"
  let agg: AggCalls
  let pause: (Double) async throws -> Void

  func run(_: RunContext) async throws -> UseCaseOutput {
    // The time limit of the use case ends this if the addresses never come.
    while true {
      if let addresses = try await agg.depositAddresses() { return UseCaseOutput(addresses) }
      try await pause(2)
    }
  }
}

struct AggChartUseCase: UseCase {
  let id = "agg.getChartBars"
  let agg: AggCalls
  let pause: (Double) async throws -> Void

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let outcome = try run.input("outcomeId")
    // Agg collects the prices of an outcome when somebody asks for them. Until then the chart is empty.
    while true {
      let chart = try await agg.chart(of: outcome)
      if chart.meta.state != .warming { return UseCaseOutput(chart) }
      try await pause(secondsToWait(chart.meta.retryAfterMs))
    }
  }
}

/// Agg says in milliseconds when to ask again.
private func secondsToWait(_ milliseconds: Int?) -> Double {
  Double(min(max(milliseconds ?? 1000, 250), 10000)) / 1000
}

struct FillAggQuote: UseCase {
  let id = "agg.paperFill"
  let agg: AggCalls
  let pause: (Double) async throws -> Void

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let quoteID = try run.input("quoteId")
    _ = try await run.step("Accept the quote") { try await agg.accept(quoteID) }
    return try await run.step("Wait until Agg is done") {
      while true {
        let status = try await agg.progress(of: quoteID)
        if status.terminal { return UseCaseOutput(status) }
        try await pause(secondsToWait(status.pollAfterMs))
      }
    }
  }
}

struct WithdrawAllFromAgg: UseCase {
  let id = "agg.withdrawAll"
  let agg: AggCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let network = try run.input("network")
    // An open order holds money that can't be withdrawn.
    let open = try await run.step("Look for open limit orders") { try await agg.openLimitOrders() }
    guard open.isEmpty else { throw AggProblem.ordersStillOpen(open.count) }

    let quote = try await run.step("Ask how much can arrive") { try await agg.withdrawable(to: network) }
    guard let balance = Decimal(string: quote.rawBalanceRaw), let most = Decimal(string: quote.maxDeliverableRaw), most > 0 else {
      throw AggProblem.nothingToWithdraw
    }
    return try await run.step("Withdraw it, and wait until it arrives") {
      do {
        return try await UseCaseOutput(agg.withdraw(TokenAmount.amount(ofUnits: balance, decimals: quote.decimals), to: network))
      } catch AggError.withdrawalNotViable {
        // The fees don't fit on top of the whole balance. Then withdraw what can arrive.
        return try await UseCaseOutput(agg.withdraw(TokenAmount.amount(ofUnits: most, decimals: quote.decimals), to: network))
      }
    }
  }
}

struct AggLimitOrderRoundTrip: UseCase {
  let id = "agg.limitOrderRoundTrip"
  let agg: AggCalls
  let pause: (Double) async throws -> Void

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let venue = try run.input("venue")
    let offer = try await run.step("Find an outcome that nobody sells for a cent") { try await self.offer(at: venue) }
    // One step in a task of its own, so that a stop or a time-out never leaves the offer open.
    return try await run.step("Offer to buy \(offer.shares) shares, and take the offer back") {
      try await Task { try await placeAndCancel(offer) }.value
    }
  }

  private func placeAndCancel(_ offer: LimitOffer) async throws -> UseCaseOutput {
    let order = try await agg.placeLimitOrder(offer)
    do {
      try await pause(2)
      let cancelled = try await agg.cancel(order.orderId)
      return UseCaseOutput(["order": order, "cancelled": cancelled] as [String: Any])
    } catch {
      throw AggProblem.notCancelled(order.orderId, underlying: error)
    }
  }

  /// The lowest price, for an outcome whose sellers all ask for more. So nobody takes the offer.
  private func offer(at venue: String) async throws -> LimitOffer {
    for market in try await agg.markets(at: venue) {
      let price = max(0.01, market.tickSize ?? 0)
      let shares = max(5, Int((market.minOrderSize ?? 0).rounded(.up)))
      for outcome in market.venueMarketOutcomes {
        // Some outcomes have no order book. The next one can do.
        guard let lowestAsk = try? await agg.orderbook(of: outcome.id).orderbook.asks.first?.price, lowestAsk > price else { continue }
        return LimitOffer(venue: market.venue, outcomeID: outcome.id, price: String(price), shares: String(shares))
      }
    }
    throw AggProblem.noQuietOutcome(venue: venue)
  }
}

struct CancelAggLimitOrders: UseCase {
  let id = "agg.cancelOpenLimitOrders"
  let agg: AggCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let open = try await run.step("Look for open limit orders") { try await agg.openLimitOrders() }
    let cancelled = try await run.step("Cancel \(open.count) orders") {
      var cancelled: [AggCancelResult] = []
      var problem: Error?
      // One that fails doesn't keep the others open.
      for order in open {
        do {
          try await cancelled.append(agg.cancel(order.id))
        } catch {
          problem = AggProblem.notCancelled(order.id, underlying: error)
        }
      }
      if let problem { throw problem }
      return cancelled
    }
    return UseCaseOutput(["cancelled": cancelled])
  }
}
