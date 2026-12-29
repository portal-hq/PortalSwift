//
//  NoahUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

func noahUseCases(_ noah: NoahCalls, pages: PartnerPages) -> [UseCase] {
  [
    ProveIdentity(noah: noah, pages: pages),
    SingleCall("noah.getPaymentMethods") { _ in try await ["paymentMethods": noah.paymentMethods()] },
    SingleCall("noah.initiatePayin") { run in
      try await noah.startPayin(of: run.input("crypto"), for: run.input("currency"), on: run.input("network"))
    },
    SingleCall("noah.simulatePayin") { run in
      try await noah.simulatePayin(of: run.input("amount"), run.input("currency"), to: run.input("paymentMethodId"))
    },
    SingleCall("noah.getPayoutCountries") { _ in try await noah.payoutCountries() },
    SingleCall("noah.getPayoutChannels") { run in try await ["channels": noah.channels(for: run.payout())] },
    SingleCall("noah.getPayoutChannelForm") { run in try await noah.form(of: run.input("channelId")) },
    QuotePayout(noah: noah),
    SingleCall("noah.initiatePayout") { run in
      try await noah.startPayout(run.input("payoutId"), of: run.input("amount"), on: run.input("network"))
    }
  ]
}

private extension RunContext {
  nonisolated func payout() throws -> Payout {
    try Payout(crypto: input("crypto"), country: input("country"), currency: input("currency"), amount: input("amount"))
  }
}

/// Opens Noah's page, where the user proves who they are.
struct ProveIdentity: UseCase {
  let id = "noah.initiateKyc"
  let noah: NoahCalls
  let pages: PartnerPages

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let page = try await run.step("Ask for the page") { try await noah.identityPage() }
    try await run.wait("Wait until you close the page") { try await pages.show(page) }
    return UseCaseOutput(["hostedUrl": page.absoluteString, "host": page.host ?? ""])
  }
}

/// A quote needs a channel and a form that fits it. The form of the inputs is one for a bank account.
struct QuotePayout: UseCase {
  let id = "noah.getPayoutQuote"
  let noah: NoahCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let payout = try run.payout()
    let form = try run.input("form")
    let channel = try await run.step("Find a bank channel") { try await noah.channels(for: payout).first { $0.paymentMethodCategory == "Bank" } }
    guard let channel else { throw NoahError.noBankChannel(country: payout.country) }
    return try await UseCaseOutput(run.step("Get a quote") { try await noah.quote(payout, through: channel.id, form: form) })
  }
}
