//
//  MeldAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// What the user buys, and how they pay for it.
struct Purchase {
  let country: String
  /// What they pay with.
  var currency: String
  /// How much they pay, written without a symbol, like `100`.
  let amount: String
  /// Meld's code for what they buy. It names the network too, like `USDC_BASE`.
  let crypto: String
  var paymentMethod: String
}

/// Buying crypto with a card or a bank transfer, through Meld. Meld compares many providers. The user
/// pays on a page of the one that was picked.
struct MeldAPI: MeldCalls {
  let connection: PortalConnection

  // MARK: - The user

  func createCustomer() async throws -> MeldCustomer {
    let portal = try await connection.portal()

    // docs:start meld-create-customer
    do {
      return try await portal.ramps.meld.createCustomer(request: MeldCreateCustomerRequest()).data
    } catch where MeldApiError.from(error)?.status == 409 {
      throw MeldProblem.customerExists(id: MeldApiError.from(error)?.meldCustomerId)
    }
    // docs:end meld-create-customer
  }

  func searchCustomer() async throws -> MeldCustomerSearchResult {
    let portal = try await connection.portal()

    // docs:start meld-search-customer
    let customers = try await portal.ramps.meld.searchCustomer().data
    // docs:end meld-search-customer

    return customers
  }

  // MARK: - Buying

  /// The wallet's address for what the user buys. A provider sends to any address it is given, so the
  /// app first makes sure that the network is one of Ethereum's kind.
  func address(for purchase: Purchase) async throws -> String {
    let portal = try await connection.portal()

    // docs:start meld-address
    let currencies = try await cryptoCurrencies(in: purchase.country)
    guard let bought = currencies.first(where: { $0.currencyCode == purchase.crypto }) else {
      throw MeldProblem.notForSale(purchase.crypto, country: purchase.country)
    }
    // Solana's chain ID is a number too. Its tokens have no contract that starts with 0x.
    guard let chainID = bought.chainId, Int(chainID) != nil, bought.contract?.hasPrefix("0x") == true else {
      throw MeldProblem.otherNetwork(purchase.crypto, network: bought.chainCode)
    }
    guard let address = await portal.getAddress("eip155:\(chainID)") else { throw SigningError.noAddress(chainID: chainID) }
    // docs:end meld-address

    return address
  }

  /// What the providers offer. The list can be empty, and then it says why.
  func quotes(for purchase: Purchase, to address: String) async throws -> MeldRetailQuoteResult {
    let portal = try await connection.portal()
    guard let amount = Double(purchase.amount) else { throw TokenAmountError(amount: purchase.amount, decimals: 2) }

    // docs:start meld-quote
    let request = MeldGetRetailQuoteRequest(
      countryCode: purchase.country,
      sourceCurrencyCode: purchase.currency,
      destinationCurrencyCode: purchase.crypto,
      sourceAmount: amount,
      walletAddress: address,
      paymentMethodType: purchase.paymentMethod
    )
    let quotes = try await portal.ramps.meld.getRetailQuote(request: request).data
    // docs:end meld-quote

    return quotes
  }

  /// Prepares the page where the user pays. Its address works once and gives access to the purchase,
  /// so it must not be logged or saved.
  func createSession(for purchase: Purchase, at provider: String, to address: String) async throws -> MeldWidgetSession {
    let portal = try await connection.portal()

    // docs:start meld-widget
    let request = MeldCreateRetailWidgetRequest(
      sessionType: .buy,
      sessionData: MeldSessionData(
        countryCode: purchase.country,
        serviceProvider: provider,
        sourceCurrencyCode: purchase.currency,
        sourceAmount: purchase.amount,
        destinationCurrencyCode: purchase.crypto,
        walletAddress: address,
        paymentMethodType: purchase.paymentMethod,
        lockFields: [.sourceAmount]
      )
    )
    let session = try await portal.ramps.meld.createRetailWidget(request: request).data
    // docs:end meld-widget

    return session
  }

  // MARK: - Transactions

  /// Meld has a transaction only after the user has started to pay.
  func transaction(ofSession sessionID: String) async throws -> MeldTransaction {
    let portal = try await connection.portal()

    // docs:start meld-session-transaction
    do {
      return try await portal.ramps.meld.getRetailTransactionBySession(sessionId: sessionID).data.transaction
    } catch where MeldApiError.from(error)?.status == 404 {
      throw MeldProblem.notPaidYet
    }
    // docs:end meld-session-transaction
  }

  func transaction(_ transactionID: String) async throws -> MeldTransaction {
    let portal = try await connection.portal()

    // docs:start meld-transaction
    let transaction = try await portal.ramps.meld.getRetailTransaction(transactionId: transactionID).data.transaction
    // docs:end meld-transaction

    return transaction
  }

  /// The newest ones of the user.
  func transactions() async throws -> MeldTransactionSearchResult {
    let portal = try await connection.portal()

    // docs:start meld-search-transactions
    let params = MeldSearchRetailTransactionsParams(limit: 10)
    let transactions = try await portal.ramps.meld.searchRetailTransactions(params: params).data
    // docs:end meld-search-transactions

    return transactions
  }

  // MARK: - What Meld offers

  func countries() async throws -> [MeldNetworkPartnerCountry] {
    let portal = try await connection.portal()

    // docs:start meld-countries
    let params = MeldGetNetworkPartnerCountriesParams(category: .cryptoOnramp)
    let countries = try await portal.ramps.meld.getNetworkPartnerCountries(params: params).data.countries
    // docs:end meld-countries

    return countries
  }

  func cryptoCurrencies(in country: String) async throws -> [MeldNetworkPartnerCurrency] {
    let portal = try await connection.portal()

    // docs:start meld-currencies
    let params = MeldGetNetworkPartnerCurrenciesParams(category: .cryptoOnramp, country: country, type: .crypto)
    let currencies = try await portal.ramps.meld.getNetworkPartnerCurrencies(params: params).data.currencies
    // docs:end meld-currencies

    return currencies
  }

  /// The smallest and largest amount that each provider takes.
  func fiatLimits(in country: String, _ currency: String) async throws -> MeldNetworkPartnerFiatLimitsResult {
    let portal = try await connection.portal()

    // docs:start meld-fiat-limits
    let params = MeldGetNetworkPartnerFiatLimitsParams(category: .cryptoOnramp, country: country, currencyCode: currency)
    let limits = try await portal.ramps.meld.getNetworkPartnerFiatLimits(params: params).data
    // docs:end meld-fiat-limits

    return limits
  }

  /// How much a user can buy with each level of identity check.
  func kycLimits(in country: String) async throws -> MeldNetworkPartnerKycLimitsResult {
    let portal = try await connection.portal()

    // docs:start meld-kyc-limits
    let params = MeldGetNetworkPartnerKycLimitsParams(category: .cryptoOnramp, country: country)
    let limits = try await portal.ramps.meld.getNetworkPartnerKycLimits(params: params).data
    // docs:end meld-kyc-limits

    return limits
  }

  func partners(in country: String) async throws -> [MeldNetworkPartner] {
    let portal = try await connection.portal()

    // docs:start meld-partners
    let params = MeldGetNetworkPartnersParams(category: .cryptoOnramp, country: country)
    let partners = try await portal.ramps.meld.getNetworkPartners(params: params).data
    // docs:end meld-partners

    return partners
  }

  func paymentMethods(in country: String, _ currency: String) async throws -> [MeldNetworkPartnerPaymentMethod] {
    let portal = try await connection.portal()

    // docs:start meld-payment-methods
    let params = MeldGetNetworkPartnerPaymentMethodsParams(category: .cryptoOnramp, country: country, currencyCode: currency)
    let methods = try await portal.ramps.meld.getNetworkPartnerPaymentMethods(params: params).data
    // docs:end meld-payment-methods

    return methods
  }

  /// Which providers can turn one currency into another.
  func routes(in country: String, from currency: String, to crypto: String) async throws -> [MeldNetworkPartnerRoute] {
    let portal = try await connection.portal()

    // docs:start meld-routes
    let params = MeldGetNetworkPartnerRoutesParams(
      category: .cryptoOnramp,
      countryCode: country,
      sourceCurrencyCode: currency,
      destinationCurrencyCode: crypto
    )
    let routes = try await portal.ramps.meld.getNetworkPartnerRoutes(params: params).data
    // docs:end meld-routes

    return routes
  }

  /// The currency and the payment methods to suggest first. `nil` when Meld has none for a country.
  func defaults(in country: String) async throws -> MeldNetworkPartnerCountryDefaults? {
    let portal = try await connection.portal()

    // docs:start meld-country-defaults
    let defaults = try await portal.ramps.meld.getNetworkPartnerCountryDefaults(countryCode: country, category: .cryptoOnramp).data
    // docs:end meld-country-defaults

    return defaults
  }
}

enum MeldProblem: LocalizedError {
  case customerExists(id: String?)
  case notForSale(String, country: String)
  case otherNetwork(String, network: String?)
  case noOffer(String?)
  case noDefaults(country: String)
  case unexpectedPage
  case notPaidYet

  var errorDescription: String? {
    switch self {
    case let .customerExists(id): return "This user has a Meld customer already\(id.map { ": \($0)" } ?? "")"
    case let .notForSale(crypto, country): return "Meld doesn't sell \(crypto) in \(country)"
    case let .otherNetwork(crypto, network): return "\(crypto) is on \(network ?? "a network without a name"). This app buys on EVM networks only"
    case let .noOffer(reason): return "No provider made an offer. \(reason ?? "Meld gave no reason")"
    case let .noDefaults(country): return "Meld has no defaults for \(country)"
    case .unexpectedPage: return "The address of the payment page isn't secure, so the app doesn't open it"
    case .notPaidYet: return "Meld has no transaction for this session yet. It makes one when the user starts to pay"
    }
  }
}

protocol MeldCalls {
  func createCustomer() async throws -> MeldCustomer
  func searchCustomer() async throws -> MeldCustomerSearchResult
  func address(for purchase: Purchase) async throws -> String
  func quotes(for purchase: Purchase, to address: String) async throws -> MeldRetailQuoteResult
  func createSession(for purchase: Purchase, at provider: String, to address: String) async throws -> MeldWidgetSession
  func transaction(ofSession sessionID: String) async throws -> MeldTransaction
  func transaction(_ transactionID: String) async throws -> MeldTransaction
  func transactions() async throws -> MeldTransactionSearchResult
  func countries() async throws -> [MeldNetworkPartnerCountry]
  func cryptoCurrencies(in country: String) async throws -> [MeldNetworkPartnerCurrency]
  func fiatLimits(in country: String, _ currency: String) async throws -> MeldNetworkPartnerFiatLimitsResult
  func kycLimits(in country: String) async throws -> MeldNetworkPartnerKycLimitsResult
  func partners(in country: String) async throws -> [MeldNetworkPartner]
  func paymentMethods(in country: String, _ currency: String) async throws -> [MeldNetworkPartnerPaymentMethod]
  func routes(in country: String, from currency: String, to crypto: String) async throws -> [MeldNetworkPartnerRoute]
  func defaults(in country: String) async throws -> MeldNetworkPartnerCountryDefaults?
}
