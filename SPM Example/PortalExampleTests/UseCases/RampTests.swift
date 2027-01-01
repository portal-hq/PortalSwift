//
//  RampTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

/// Noah and Meld, with fake partners and a page that nobody has to close.
@MainActor
final class RampTests: XCTestCase {
  private let noah = FakeNoah()
  private let meld = FakeMeld()
  private let pages = FakePages()

  func testTheIdentityPageIsOpenedAndItsAddressStaysHidden() async throws {
    let record = try await run(useCase("noah.initiateKyc"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(pages.shown, ["https://checkout.sandbox.noah.com/kyc?session=identity-1"])
    XCTAssertEqual(record.json?.hidden.contains("identity-1"), false, record.json?.hidden ?? "")
    XCTAssertEqual(record.result?["host"]?.leafText, "checkout.sandbox.noah.com")
  }

  /// The first channel can be one that the form doesn't fit.
  func testAPayoutQuoteUsesABankChannel() async throws {
    let record = try await run(useCase("noah.getPayoutQuote"), in: .ready)
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(noah.asked, ["channels USDC_TEST US USD 0.01", "quote 0.01 USD through bank for John"])

    noah.categories = ["Card"]
    let without = try await run(useCase("noah.getPayoutQuote"))
    XCTAssertEqual(without.reason?.hidden, "Noah has no bank channel for US")
  }

  func testABoughtCurrencyGoesThroughAllSteps() async throws {
    let record = try await run(useCase("meld.buyFlow"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(record.steps.map(\.name), [
      "Get what to suggest", "Find the address for ETH", "Ask for offers", "Prepare the page of TRANSAK", "Wait until you close the page",
      "Read the transaction"
    ])
    // The country's own currency and first payment method, not the ones of the inputs.
    XCTAssertEqual(meld.asked.last, "transaction of s1")
    XCTAssertEqual(meld.asked[1], "quote 100 EUR by SEPA for ETH to 0xme")
    XCTAssertEqual(meld.asked[2], "session at TRANSAK for 100 EUR to 0xme")
  }

  /// The address gives access to the purchase, so it is shown to nobody.
  func testTheAddressOfAPaymentPageStaysHidden() async throws {
    let record = try await run(useCase("meld.openWidget"))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(pages.shown, [FakeMeld.page])
    let shown = [record.json?.hidden ?? "", "\(record.summary.map(\.value.hidden))", "\(record.checks.map(\.detail))"].joined()
    XCTAssertFalse(shown.contains("secret-session-token"), shown)
    XCTAssertFalse(shown.contains("widget.example.com"), shown)
  }

  func testAPageThatIsNotSecureIsNotOpened() async throws {
    meld.widgetURL = "http://widget.example.com"
    let record = try await run(useCase("meld.openWidget"))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(pages.shown, [])
  }

  func testNoOfferSaysWhy() async throws {
    meld.offers = 0
    let record = try await run(useCase("meld.createWidget"))
    XCTAssertEqual(record.reason?.hidden, "No provider made an offer. The amount is too small")
    XCTAssertEqual(meld.asked.count, 1)
  }

  func testStopClosesThePage() async throws {
    pages.staysOpen = true
    let spec = try ExampleSpec(bundle: .main)
    let entry = try XCTUnwrap(spec.catalog.entry("meld.openWidget"))
    let runner = try UseCaseRunner(
      useCases: [useCase("meld.openWidget")], journal: .temporary, masker: Masker(), log: FakeLog(), appState: { .ready }, config: { .sample }
    )
    let progress = try runner.start(entry, inputs: spec.defaultInputs(for: entry, environment: .staging))
    for await steps in progress.$steps.values where steps.last?.name == "Wait until you close the page" {
      break
    }
    progress.stopAfterThisStep()
    let record = try await progress.end()
    XCTAssertEqual(record.outcome, .stopped)
  }

  private func useCase(_ id: String) throws -> UseCase {
    let all = noahUseCases(noah, pages: pages) + meldUseCases(meld, pages: pages)
    return try XCTUnwrap(all.first { $0.id == id })
  }
}

@MainActor
private final class FakePages: PartnerPages {
  private(set) var shown: [String] = []
  var staysOpen = false

  func show(_ page: URL) async throws {
    shown.append(page.absoluteString)
    if staysOpen { try await Task.sleep(nanoseconds: 60_000_000_000) }
  }
}

private final class FakeNoah: NoahCalls {
  private(set) var asked: [String] = []
  var categories = ["Card", "Bank"]

  func identityPage() async throws -> URL { try XCTUnwrap(URL(string: "https://checkout.sandbox.noah.com/kyc?session=identity-1")) }
  func paymentMethods() async throws -> [NoahPaymentMethod] { throw NotFaked() }
  func startPayin(of _: String, for _: String, on _: String) async throws -> NoahInitiatePayinData { throw NotFaked() }
  func simulatePayin(of _: String, _: String, to _: String) async throws -> NoahSimulatePayinData { throw NotFaked() }
  func payoutCountries() async throws -> NoahGetPayoutCountriesData { throw NotFaked() }
  func form(of _: String) async throws -> NoahGetPayoutChannelFormData { throw NotFaked() }
  func startPayout(_: String, of _: String, on _: String) async throws -> NoahInitiatePayoutData { throw NotFaked() }

  func channels(for payout: Payout) async throws -> [NoahChannel] {
    asked.append("channels \(payout.crypto) \(payout.country) \(payout.currency) \(payout.amount)")
    return categories.map {
      NoahChannel(
        id: $0.lowercased(), paymentMethodCategory: $0, paymentMethodType: "BankAch", fiatCurrency: payout.currency, country: payout.country,
        limits: NoahChannelLimits(minLimit: "0"), rate: "1", processingSeconds: 1
      )
    }
  }

  func quote(_ payout: Payout, through channelID: String, form: String) async throws -> NoahGetPayoutQuoteData {
    asked.append("quote \(payout.amount) \(payout.currency) through \(channelID) for \(form.contains("John") ? "John" : "nobody")")
    let json = #"{ "payoutId": "o1", "totalFee": "0.5", "cryptoAmountEstimate": "0.51", "cryptoAuthorizedAmount": "0.6", "formSessionId": "f1" }"#
    return try JSONDecoder().decode(NoahGetPayoutQuoteData.self, from: Data(json.utf8))
  }
}

private final class FakeMeld: MeldCalls {
  static let page = "https://widget.example.com/?token=secret-session-token"

  private(set) var asked: [String] = []
  var offers = 2
  var widgetURL = FakeMeld.page

  func address(for _: Purchase) async throws -> String { "0xme" }

  func defaults(in country: String) async throws -> MeldNetworkPartnerCountryDefaults? {
    asked.append("defaults \(country)")
    return try decode(#"{ "countryCode": "DE", "category": "CRYPTO_ONRAMP", "currencyCode": "EUR", "paymentMethods": ["SEPA", "CARD"] }"#)
  }

  func quotes(for purchase: Purchase, to address: String) async throws -> MeldRetailQuoteResult {
    asked.append("quote \(purchase.amount) \(purchase.currency) by \(purchase.paymentMethod) for \(purchase.crypto) to \(address)")
    let offer = """
    { "transactionType": "CRYPTO_PURCHASE", "sourceAmount": 100, "sourceCurrencyCode": "EUR", "destinationAmount": 0.02,
      "destinationCurrencyCode": "ETH", "exchangeRate": 5000, "transactionFee": 1, "totalFee": 1, "paymentMethodType": "SEPA",
      "serviceProvider": "TRANSAK" }
    """
    let all = Array(repeating: offer, count: offers).joined(separator: ",")
    return try decode("{ \"quotes\": [\(all)], \"message\": \"The amount is too small\" }")
  }

  func createSession(for purchase: Purchase, at provider: String, to address: String) async throws -> MeldWidgetSession {
    asked.append("session at \(provider) for \(purchase.amount) \(purchase.currency) to \(address)")
    return try decode("""
    { "id": "s1", "token": "secret-session-token", "customerId": "c1", "externalCustomerId": "e1", "widgetUrl": "\(widgetURL)" }
    """)
  }

  func transaction(ofSession sessionID: String) async throws -> MeldTransaction {
    asked.append("transaction of \(sessionID)")
    return try decode("""
    { "id": "t1", "sessionId": "s1", "status": "SETTLED", "transactionType": "CRYPTO_PURCHASE", "serviceProvider": "TRANSAK",
      "sourceAmount": 100, "destinationAmount": 0.02, "createdAt": "2026-12-29T00:00:00Z", "updatedAt": "2026-12-29T00:00:00Z" }
    """)
  }

  func createCustomer() async throws -> MeldCustomer { throw NotFaked() }
  func searchCustomer() async throws -> MeldCustomerSearchResult { throw NotFaked() }
  func transaction(_: String) async throws -> MeldTransaction { throw NotFaked() }
  func transactions() async throws -> MeldTransactionSearchResult { throw NotFaked() }
  func countries() async throws -> [MeldNetworkPartnerCountry] { throw NotFaked() }
  func cryptoCurrencies(in _: String) async throws -> [MeldNetworkPartnerCurrency] { throw NotFaked() }
  func fiatLimits(in _: String, _: String) async throws -> MeldNetworkPartnerFiatLimitsResult { throw NotFaked() }
  func kycLimits(in _: String) async throws -> MeldNetworkPartnerKycLimitsResult { throw NotFaked() }
  func partners(in _: String) async throws -> [MeldNetworkPartner] { throw NotFaked() }
  func paymentMethods(in _: String, _: String) async throws -> [MeldNetworkPartnerPaymentMethod] { throw NotFaked() }
  func routes(in _: String, from _: String, to _: String) async throws -> [MeldNetworkPartnerRoute] { throw NotFaked() }

  private func decode<Value: Decodable>(_ json: String) throws -> Value { try JSONDecoder().decode(Value.self, from: Data(json.utf8)) }
}
