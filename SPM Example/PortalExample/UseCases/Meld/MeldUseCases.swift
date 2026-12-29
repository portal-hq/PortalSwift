//
//  MeldUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

func meldUseCases(_ meld: MeldCalls, pages: PartnerPages) -> [UseCase] {
  [
    BuyWithMeld(meld: meld, pages: pages),
    SingleCall("meld.createCustomer") { _ in try await meld.createCustomer() },
    SingleCall("meld.searchCustomer") { _ in try await meld.searchCustomer() },
    SingleCall("meld.getQuote") { run in
      let purchase = try run.purchase()
      return try await meld.quotes(for: purchase, to: meld.address(for: purchase))
    },
    CreateMeldWidget(meld: meld),
    OpenMeldWidget(meld: meld, pages: pages),
    SingleCall("meld.getTransactionBySession") { run in try await meld.transaction(ofSession: run.input("sessionId")) },
    SingleCall("meld.searchTransactions") { _ in try await meld.transactions() },
    SingleCall("meld.getTransaction") { run in try await meld.transaction(run.input("transactionId")) },
    SingleCall("meld.getCountries") { _ in try await ["countries": meld.countries()] },
    SingleCall("meld.getCurrencies") { run in try await ["currencies": meld.cryptoCurrencies(in: run.input("country"))] },
    SingleCall("meld.getFiatLimits") { run in try await meld.fiatLimits(in: run.input("country"), run.input("currency")) },
    SingleCall("meld.getKycLimits") { run in try await meld.kycLimits(in: run.input("country")) },
    SingleCall("meld.getPartners") { run in try await ["partners": meld.partners(in: run.input("country"))] },
    SingleCall("meld.getPaymentMethods") { run in
      try await ["paymentMethods": meld.paymentMethods(in: run.input("country"), run.input("currency"))]
    },
    SingleCall("meld.getRoutes") { run in
      try await ["routes": meld.routes(in: run.input("country"), from: run.input("currency"), to: run.input("crypto"))]
    },
    SingleCall("meld.getCountryDefaults") { run in
      let country = try run.input("country")
      guard let defaults = try await meld.defaults(in: country) else { throw MeldProblem.noDefaults(country: country) }
      return defaults
    }
  ]
}

private extension RunContext {
  nonisolated func purchase() throws -> Purchase {
    try Purchase(
      country: input("country"), currency: input("currency"), amount: input("amount"), crypto: input("crypto"),
      paymentMethod: input("paymentMethod")
    )
  }

  /// Takes the first offer, and prepares the page where the user pays.
  func session(for purchase: Purchase, _ meld: MeldCalls) async throws -> MeldWidgetSession {
    let address = try await step("Find the address for \(purchase.crypto)") { try await meld.address(for: purchase) }
    let offers = try await step("Ask for offers") { try await meld.quotes(for: purchase, to: address) }
    guard let offer = offers.quotes.first else { throw MeldProblem.noOffer(offers.error ?? offers.message) }
    return try await step("Prepare the page of \(offer.serviceProvider)") {
      try await meld.createSession(for: purchase, at: offer.serviceProvider, to: address)
    }
  }

  func showPage(of session: MeldWidgetSession, on pages: PartnerPages) async throws {
    guard let page = URL(string: session.widgetUrl), page.scheme == "https" else { throw MeldProblem.unexpectedPage }
    try await wait("Wait until you close the page") { try await pages.show(page) }
  }
}

struct CreateMeldWidget: UseCase {
  let id = "meld.createWidget"
  let meld: MeldCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    try await UseCaseOutput(run.session(for: run.purchase(), meld))
  }
}

/// The page of a session opens once, so this makes a session of its own.
struct OpenMeldWidget: UseCase {
  let id = "meld.openWidget"
  let meld: MeldCalls
  let pages: PartnerPages

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let session = try await run.session(for: run.purchase(), meld)
    try await run.showPage(of: session, on: pages)
    return UseCaseOutput(session)
  }
}

/// Everything an app does when a user buys crypto, from what to suggest to the transaction.
struct BuyWithMeld: UseCase {
  let id = "meld.buyFlow"
  let meld: MeldCalls
  let pages: PartnerPages

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let country = try run.input("country")
    let defaults = try await run.step("Get what to suggest") { try await meld.defaults(in: country) }
    guard let defaults, let paymentMethod = defaults.paymentMethods.first else { throw MeldProblem.noDefaults(country: country) }
    let purchase = try Purchase(
      country: country, currency: defaults.currencyCode, amount: run.input("amount"), crypto: run.input("crypto"), paymentMethod: paymentMethod
    )
    let session = try await run.session(for: purchase, meld)
    try await run.showPage(of: session, on: pages)
    return try await UseCaseOutput(run.step("Read the transaction") { try await meld.transaction(ofSession: session.id) })
  }
}
