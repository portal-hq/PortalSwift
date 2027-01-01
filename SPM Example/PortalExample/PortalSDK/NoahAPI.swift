//
//  NoahAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// What to pay out: an amount in the currency of a country, from a crypto currency.
struct Payout {
  let crypto: String
  let country: String
  let currency: String
  let amount: String
}

/// Moving money between a bank account and the wallet, through Noah. Noah has to know who the user is
/// first, except for the reads about payout countries and channels.
struct NoahAPI: NoahCalls {
  let connection: PortalConnection

  // MARK: - Who the user is

  /// The page where the user proves who they are. Asking again returns the same page.
  func identityPage() async throws -> URL {
    let portal = try await connection.portal()

    // docs:start noah-kyc
    let request = NoahInitiateKycRequest(
      returnUrl: "https://example.com/kyc-return",
      fiatOptions: [NoahFiatOption(fiatCurrencyCode: "USD")],
      customerType: .individual
    )
    let page = try await portal.ramps.noah.initiateKyc(request: request).data.hostedUrl

    // Open only what is really Noah's.
    guard let url = URL(string: page), url.scheme == "https", url.host?.hasSuffix(".noah.com") == true else {
      throw NoahError.unexpectedPage
    }
    // docs:end noah-kyc

    return url
  }

  /// The bank accounts that the user can pay from and to.
  func paymentMethods() async throws -> [NoahPaymentMethod] {
    let portal = try await connection.portal()

    // docs:start noah-payment-methods
    let methods = try await portal.ramps.noah.getPaymentMethods().data.paymentMethods
    // docs:end noah-payment-methods

    return methods
  }

  // MARK: - Money in

  /// The bank account to send money to. Noah turns what arrives there into crypto, and sends that to
  /// the wallet.
  func startPayin(of crypto: String, for currency: String, on chainID: String) async throws -> NoahInitiatePayinData {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }

    // docs:start noah-payin
    let request = NoahInitiatePayinRequest(
      fiatCurrency: currency,
      cryptoCurrency: crypto,
      network: chainID,
      destinationAddress: address
    )
    let payin = try await portal.ramps.noah.initiatePayin(request: request).data
    // docs:end noah-payin

    return payin
  }

  /// Acts as if the user had sent the money. Noah's sandbox only.
  func simulatePayin(of amount: String, _ currency: String, to paymentMethodID: String) async throws -> NoahSimulatePayinData {
    let portal = try await connection.portal()

    // docs:start noah-simulate-payin
    let request = NoahSimulatePayinRequest(paymentMethodId: paymentMethodID, fiatAmount: amount, fiatCurrency: currency)
    let deposit = try await portal.ramps.noah.simulatePayin(request: request).data
    // docs:end noah-simulate-payin

    return deposit
  }

  // MARK: - Money out

  /// The countries that Noah pays out in, each with its currencies.
  func payoutCountries() async throws -> NoahGetPayoutCountriesData {
    let portal = try await connection.portal()

    // docs:start noah-payout-countries
    let countries = try await portal.ramps.noah.getPayoutCountries().data
    // docs:end noah-payout-countries

    return countries
  }

  /// The ways to pay out, like a bank transfer, each with its price.
  func channels(for payout: Payout) async throws -> [NoahChannel] {
    let portal = try await connection.portal()

    // docs:start noah-payout-channels
    let request = NoahGetPayoutChannelsRequest(
      cryptoCurrency: payout.crypto,
      country: payout.country,
      fiatCurrency: payout.currency,
      fiatAmount: payout.amount
    )
    let channels = try await portal.ramps.noah.getPayoutChannels(request: request).data.items
    // docs:end noah-payout-channels

    return channels
  }

  /// What the user has to fill in to be paid through a channel, as a JSON schema.
  func form(of channelID: String) async throws -> NoahGetPayoutChannelFormData {
    let portal = try await connection.portal()

    // docs:start noah-payout-form
    let form = try await portal.ramps.noah.getPayoutChannelForm(channelId: channelID).data
    // docs:end noah-payout-form

    return form
  }

  /// `form` is JSON that follows the channel's schema.
  func quote(_ payout: Payout, through channelID: String, form: String) async throws -> NoahGetPayoutQuoteData {
    let portal = try await connection.portal()

    // docs:start noah-payout-quote
    let request = try NoahGetPayoutQuoteRequest(
      channelId: channelID,
      cryptoCurrency: payout.crypto,
      fiatAmount: payout.amount,
      form: decoded(form),
      fiatCurrency: payout.currency
    )
    let quote = try await portal.ramps.noah.getPayoutQuote(request: request).data
    // docs:end noah-payout-quote

    return quote
  }

  /// The address to send the crypto to. Noah pays the user's bank when at least `amount` arrives there.
  func startPayout(_ payoutID: String, of amount: String, on chainID: String) async throws -> NoahInitiatePayoutData {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }

    // docs:start noah-payout
    // Noah compares these with the ones in the trigger, so both get the same values.
    let nonce = UUID().uuidString
    let expiry = Date().addingTimeInterval(24 * 60 * 60).formatted(.iso8601)
    let trigger = NoahSingleOnchainDepositSourceTriggerInput(
      conditions: [
        NoahSingleOnchainDepositSourceTriggerCondition(
          amountConditions: [NoahSingleOnchainDepositSourceTriggerAmountCondition(comparisonOperator: .gteq, value: amount)],
          network: chainID
        )
      ],
      sourceAddress: address,
      expiry: expiry,
      nonce: nonce
    )
    let request = NoahInitiatePayoutRequest(
      payoutId: payoutID,
      sourceAddress: address,
      expiry: expiry,
      nonce: nonce,
      network: chainID,
      trigger: .single(trigger)
    )
    let payout = try await portal.ramps.noah.initiatePayout(request: request).data
    // docs:end noah-payout

    return payout
  }

  private func decoded<Form: Decodable>(_ json: String) throws -> Form {
    try JSONDecoder().decode(Form.self, from: Data(json.utf8))
  }
}

enum NoahError: LocalizedError {
  case unexpectedPage
  case noBankChannel(country: String)

  var errorDescription: String? {
    switch self {
    case .unexpectedPage: return "The page isn't one of Noah's, so the app doesn't open it"
    case let .noBankChannel(country): return "Noah has no bank channel for \(country)"
    }
  }
}

protocol NoahCalls {
  func identityPage() async throws -> URL
  func paymentMethods() async throws -> [NoahPaymentMethod]
  func startPayin(of crypto: String, for currency: String, on chainID: String) async throws -> NoahInitiatePayinData
  func simulatePayin(of amount: String, _ currency: String, to paymentMethodID: String) async throws -> NoahSimulatePayinData
  func payoutCountries() async throws -> NoahGetPayoutCountriesData
  func channels(for payout: Payout) async throws -> [NoahChannel]
  func form(of channelID: String) async throws -> NoahGetPayoutChannelFormData
  func quote(_ payout: Payout, through channelID: String, form: String) async throws -> NoahGetPayoutQuoteData
  func startPayout(_ payoutID: String, of amount: String, on chainID: String) async throws -> NoahInitiatePayoutData
}
