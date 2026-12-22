//
//  NoahCodableTests.swift
//  PortalSwift
//
//  Created by Ahmed Ragab
//

import AnyCodable
import Foundation
@testable import PortalSwift
import XCTest

final class NoahCodableTests: XCTestCase {
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()
}

// MARK: - Request round-trips

extension NoahCodableTests {
  func test_initiateKycRequest_roundTrips() throws {
    let original = NoahInitiateKycRequest.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahInitiateKycRequest.self, from: data)
    XCTAssertEqual(decoded.returnUrl, original.returnUrl)
    XCTAssertEqual(decoded.customerType, original.customerType)
    XCTAssertEqual(decoded.fiatOptions?.first?.fiatCurrencyCode, "USD")
    XCTAssertNotNil(decoded.metadata)
    XCTAssertNotNil(decoded.form)
  }

  func test_initiatePayinRequest_roundTrips() throws {
    let original = NoahInitiatePayinRequest.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahInitiatePayinRequest.self, from: data)
    XCTAssertEqual(decoded.fiatCurrency, original.fiatCurrency)
    XCTAssertEqual(decoded.cryptoCurrency, original.cryptoCurrency)
    XCTAssertEqual(decoded.network, original.network)
    XCTAssertEqual(decoded.destinationAddress, original.destinationAddress)
  }

  func test_simulatePayinRequest_roundTrips() throws {
    let original = NoahSimulatePayinRequest.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahSimulatePayinRequest.self, from: data)
    XCTAssertEqual(decoded.paymentMethodId, original.paymentMethodId)
    XCTAssertEqual(decoded.fiatAmount, original.fiatAmount)
    XCTAssertEqual(decoded.fiatCurrency, original.fiatCurrency)
  }

  func test_getPayoutChannelsRequest_roundTrips() throws {
    let original = NoahGetPayoutChannelsRequest.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahGetPayoutChannelsRequest.self, from: data)
    XCTAssertEqual(decoded.country, original.country)
    XCTAssertEqual(decoded.cryptoCurrency, original.cryptoCurrency)
    XCTAssertEqual(decoded.fiatCurrency, original.fiatCurrency)
    XCTAssertEqual(decoded.fiatAmount, original.fiatAmount)
    XCTAssertEqual(decoded.pageToken, original.pageToken)
  }

  func test_getPaymentMethodsRequest_roundTrips() throws {
    let original = NoahGetPaymentMethodsRequest(pageSize: 25, pageToken: "tok-1", capability: .payinTo)
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahGetPaymentMethodsRequest.self, from: data)
    XCTAssertEqual(decoded.pageSize, 25)
    XCTAssertEqual(decoded.pageToken, "tok-1")
    XCTAssertEqual(decoded.capability, .payinTo)
  }

  func test_getPayoutQuoteRequest_roundTrips() throws {
    let original = NoahGetPayoutQuoteRequest.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahGetPayoutQuoteRequest.self, from: data)
    XCTAssertEqual(decoded.channelId, original.channelId)
    XCTAssertEqual(decoded.fiatAmount, original.fiatAmount)
    XCTAssertEqual(decoded.paymentMethodId, original.paymentMethodId)
    XCTAssertNotNil(decoded.form)
  }

  func test_initiatePayoutRequest_roundTrips() throws {
    let original = NoahInitiatePayoutRequest.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahInitiatePayoutRequest.self, from: data)
    XCTAssertEqual(decoded.payoutId, original.payoutId)
    XCTAssertEqual(decoded.sourceAddress, original.sourceAddress)
    XCTAssertEqual(decoded.expiry, original.expiry)
    XCTAssertEqual(decoded.nonce, original.nonce)
    XCTAssertEqual(decoded.network, original.network)
    guard case let .single(single)? = decoded.trigger else {
      return XCTFail("Expected a single trigger variant")
    }
    XCTAssertEqual(single.type, "SingleOnchainDepositSourceTriggerInput")
  }

  func test_initiatePayoutRequest_quotedTrigger_roundTrips() throws {
    let original = NoahInitiatePayoutRequest.stub(
      trigger: .quoted(.stub()),
      businessFee: .stub()
    )
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahInitiatePayoutRequest.self, from: data)
    guard case let .quoted(quoted)? = decoded.trigger else {
      return XCTFail("Expected a quoted trigger variant")
    }
    XCTAssertEqual(quoted.type, "QuotedOnchainDepositSourceTriggerInput")
    XCTAssertEqual(quoted.signedQuote, "signed-quote-1")
    XCTAssertEqual(decoded.businessFee?.feePct, "1.5")
  }

  func test_initiatePayoutRequest_permanentTrigger_usesPascalCaseKeys() throws {
    let original = NoahInitiatePayoutRequest.stub(trigger: .permanent(.stub(networkAgnostic: true)))
    let data = try encoder.encode(original)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let trigger = try XCTUnwrap(json["trigger"] as? [String: Any])

    XCTAssertEqual(trigger["Type"] as? String, "PermanentOnchainDepositSourceTriggerInput")
    XCTAssertEqual(trigger["NetworkAgnostic"] as? Bool, true)
    let conditions = try XCTUnwrap(trigger["Conditions"] as? [[String: Any]])
    XCTAssertNotNil(conditions.first?["Network"])
    // Permanent triggers must not carry amount conditions.
    XCTAssertNil(conditions.first?["AmountConditions"])
  }

  func test_getPayoutQuoteRequest_cryptoAmountAndBusinessFee_roundTrips() throws {
    let original = NoahGetPayoutQuoteRequest(
      channelId: "ch-1",
      cryptoCurrency: "USDC",
      cryptoAmount: "50",
      quoted: true,
      businessFee: .stub()
    )
    XCTAssertNil(original.fiatAmount)
    XCTAssertEqual(original.cryptoAmount, "50")

    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahGetPayoutQuoteRequest.self, from: data)
    XCTAssertNil(decoded.fiatAmount)
    XCTAssertEqual(decoded.cryptoAmount, "50")
    XCTAssertEqual(decoded.quoted, true)
    XCTAssertEqual(decoded.businessFee?.fiatCurrency, "USD")

    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertNil(json["fiatAmount"])
    let businessFee = try XCTUnwrap(json["businessFee"] as? [String: Any])
    XCTAssertEqual(businessFee["FeePct"] as? String, "1.5")
  }

  func test_getPayoutQuoteRequest_fiatAmountInitializer_excludesCryptoAmount() throws {
    let request = NoahGetPayoutQuoteRequest(
      channelId: "ch-1",
      cryptoCurrency: "USDC",
      fiatAmount: "100.00"
    )
    XCTAssertEqual(request.fiatAmount, "100.00")
    XCTAssertNil(request.cryptoAmount)

    let data = try encoder.encode(request)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(json["fiatAmount"] as? String, "100.00")
    XCTAssertNil(json["cryptoAmount"])
  }

  func test_getPayoutQuoteResponse_disclosureFields_roundTrip() throws {
    let original = NoahGetPayoutQuoteResponse.stub(
      data: .stub(cryptoCurrency: "USDC", fiatCurrency: "USD", fiatAmount: "100.00")
    )
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahGetPayoutQuoteResponse.self, from: data)
    XCTAssertEqual(decoded.data.cryptoCurrency, "USDC")
    XCTAssertEqual(decoded.data.fiatCurrency, "USD")
    XCTAssertEqual(decoded.data.fiatAmount, "100.00")
  }

  func test_initiatePayinRequest_businessFees_roundTrips() throws {
    let original = NoahInitiatePayinRequest.stub(businessFees: ["BankAch": .stub()])
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahInitiatePayinRequest.self, from: data)
    XCTAssertEqual(decoded.businessFees?["BankAch"]?.feeBase, "0.50")

    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let fees = try XCTUnwrap(json["businessFees"] as? [String: Any])
    let ach = try XCTUnwrap(fees["BankAch"] as? [String: Any])
    XCTAssertEqual(ach["FeeBase"] as? String, "0.50")
  }

  func test_initiatePayoutRequest_triggerUsesPascalCaseKeys() throws {
    let original = NoahInitiatePayoutRequest.stub()
    let data = try encoder.encode(original)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let trigger = try XCTUnwrap(json["trigger"] as? [String: Any])

    XCTAssertEqual(trigger["Type"] as? String, "SingleOnchainDepositSourceTriggerInput")
    XCTAssertNotNil(trigger["Conditions"])
    XCTAssertNotNil(trigger["SourceAddress"])
    XCTAssertNotNil(trigger["Expiry"])
    XCTAssertNotNil(trigger["Nonce"])

    let conditions = try XCTUnwrap(trigger["Conditions"] as? [[String: Any]])
    let firstCondition = try XCTUnwrap(conditions.first)
    XCTAssertNotNil(firstCondition["Network"])
    let amountConditions = try XCTUnwrap(firstCondition["AmountConditions"] as? [[String: Any]])
    let firstAmount = try XCTUnwrap(amountConditions.first)
    XCTAssertEqual(firstAmount["ComparisonOperator"] as? String, "GTEQ")
    XCTAssertNotNil(firstAmount["Value"])
  }
}

// MARK: - Response round-trips

extension NoahCodableTests {
  func test_initiateKycResponse_roundTrips() throws {
    let original = NoahInitiateKycResponse.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahInitiateKycResponse.self, from: data)
    XCTAssertEqual(decoded.data.hostedUrl, original.data.hostedUrl)
    XCTAssertNil(decoded.metadata)
  }

  func test_initiatePayinResponse_roundTrips() throws {
    let original = NoahInitiatePayinResponse.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahInitiatePayinResponse.self, from: data)
    XCTAssertEqual(decoded.data.payinId, original.data.payinId)
    XCTAssertEqual(decoded.data.bankDetails.accountNumber, original.data.bankDetails.accountNumber)
  }

  func test_simulatePayinResponse_roundTrips() throws {
    let original = NoahSimulatePayinResponse.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahSimulatePayinResponse.self, from: data)
    XCTAssertEqual(decoded.data.fiatDepositId, original.data.fiatDepositId)
  }

  func test_getPaymentMethodsResponse_roundTrips() throws {
    let original = NoahGetPaymentMethodsResponse.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahGetPaymentMethodsResponse.self, from: data)
    XCTAssertEqual(decoded.data.paymentMethods.count, original.data.paymentMethods.count)
    XCTAssertEqual(decoded.data.paymentMethods.first?.paymentMethodCategory, "Bank")
    XCTAssertEqual(decoded.data.paymentMethods.first?.country, "US")
    XCTAssertEqual(decoded.data.paymentMethods.first?.displayDetails.type, "BankAccount")
  }

  func test_getPayoutCountriesResponse_roundTrips() throws {
    let original = NoahGetPayoutCountriesResponse.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahGetPayoutCountriesResponse.self, from: data)
    XCTAssertEqual(decoded.data.countries["US"], original.data.countries["US"])
    XCTAssertEqual(decoded.data.countries["GB"], original.data.countries["GB"])
  }

  func test_getPayoutChannelsResponse_roundTrips() throws {
    let original = NoahGetPayoutChannelsResponse.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahGetPayoutChannelsResponse.self, from: data)
    XCTAssertEqual(decoded.data.items.first?.id, original.data.items.first?.id)
    XCTAssertEqual(decoded.data.items.first?.limits.minLimit, original.data.items.first?.limits.minLimit)
    XCTAssertEqual(decoded.data.items.first?.paymentMethodCategory, "Bank")
  }

  func test_getPayoutChannelFormResponse_roundTrips() throws {
    let original = NoahGetPayoutChannelFormResponse.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahGetPayoutChannelFormResponse.self, from: data)
    XCTAssertEqual(decoded.data.formMetadata?.contentHash, original.data.formMetadata?.contentHash)
    XCTAssertNotNil(decoded.data.formSchema)
  }

  func test_getPayoutQuoteResponse_roundTrips() throws {
    let original = NoahGetPayoutQuoteResponse.stub(data: .stub(nextStep: .stub()))
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahGetPayoutQuoteResponse.self, from: data)
    XCTAssertEqual(decoded.data.payoutId, original.data.payoutId)
    XCTAssertEqual(decoded.data.nextStep?.stepId, "step-1")
    XCTAssertEqual(decoded.data.nextStep?.stepType, .dataEntry)
  }

  func test_initiatePayoutResponse_roundTrips() throws {
    let original = NoahInitiatePayoutResponse.stub()
    let data = try encoder.encode(original)
    let decoded = try decoder.decode(NoahInitiatePayoutResponse.self, from: data)
    XCTAssertEqual(decoded.data.destinationAddress, original.data.destinationAddress)
    XCTAssertEqual(decoded.data.conditions?.count, original.data.conditions?.count)
  }
}

// MARK: - Envelope behaviour

extension NoahCodableTests {
  func test_response_decodes_dataOnly_envelope() throws {
    let json = """
    { "data": { "hostedUrl": "https://noah.example.com/kyc/xyz" } }
    """.data(using: .utf8)!

    let decoded = try decoder.decode(NoahInitiateKycResponse.self, from: json)
    XCTAssertEqual(decoded.data.hostedUrl, "https://noah.example.com/kyc/xyz")
    XCTAssertNil(decoded.metadata)
  }

  func test_response_decodes_dataWithMetadata_envelope() throws {
    let json = """
    {
      "data": { "hostedUrl": "https://x" },
      "metadata": { "anything": "goes" }
    }
    """.data(using: .utf8)!

    let decoded = try decoder.decode(NoahInitiateKycResponse.self, from: json)
    XCTAssertEqual(decoded.data.hostedUrl, "https://x")
    XCTAssertEqual(decoded.metadata?["anything"]?.value as? String, "goes")
  }
}

// MARK: - AnyCodable fields

extension NoahCodableTests {
  func test_kycRequest_encodesAnyCodableMetadataAsJsonObject() throws {
    let request = NoahInitiateKycRequest(
      returnUrl: "https://example.com",
      metadata: [
        "userId": AnyCodable("user-1"),
        "count": AnyCodable(42)
      ]
    )

    let data = try encoder.encode(request)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let metadata = try XCTUnwrap(json["metadata"] as? [String: Any])
    XCTAssertEqual(metadata["userId"] as? String, "user-1")
    XCTAssertEqual(metadata["count"] as? Int, 42)
  }

  func test_payoutQuoteRequest_encodesAnyCodableFormAsJsonObject() throws {
    let request = NoahGetPayoutQuoteRequest(
      channelId: "ch-1",
      cryptoCurrency: "USDC",
      fiatAmount: "1",
      form: [
        "accountNumber": AnyCodable("1234"),
        "country": AnyCodable("US")
      ]
    )

    let data = try encoder.encode(request)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let form = try XCTUnwrap(json["form"] as? [String: Any])
    XCTAssertEqual(form["accountNumber"] as? String, "1234")
    XCTAssertEqual(form["country"] as? String, "US")
  }
}

// MARK: - Shapes from connect-api's schema (SDK-305)

extension NoahCodableTests {
  private func decode<T: Decodable>(_: T.Type, _ json: String) throws -> T {
    try decoder.decode(T.self, from: Data(json.utf8))
  }

  func test_bankDetails_decodesDestinationAddressAndVirtualAccountId() throws {
    let json = """
    {
      "paymentMethodId": "pm-1", "paymentMethodType": "BankAch", "accountNumber": "123456789",
      "cryptoCurrency": "USDC", "network": "eip155:1",
      "fee": { "fiatCurrencyCode": "USD", "totalFeePct": "0.5", "totalFeeBase": "1", "totalFeeMin": "1" },
      "destinationAddress": { "address": "0xdestination" },
      "virtualAccountId": "va-1"
    }
    """

    let details = try decode(NoahBankDetails.self, json)

    XCTAssertEqual(details.destinationAddress?.address, "0xdestination")
    XCTAssertEqual(details.virtualAccountId, "va-1")
  }

  func test_channel_decodesCryptoLimitsFeeConfigAndAnUnlistedPaymentMethodType() throws {
    let json = """
    {
      "id": "channel-1", "paymentMethodCategory": "Bank", "paymentMethodType": "BankFasterPaymentsNew",
      "fiatCurrency": "GBP", "country": "GB", "limits": { "minLimit": "10" }, "rate": "0.79", "processingSeconds": 60,
      "cryptoLimits": { "minLimit": "12.5", "maxLimit": "10000" },
      "feeConfig": { "fixed": "1", "percentage": "0.5", "fiatCurrency": "GBP" },
      "paymentMethods": [{
        "id": "pm-1", "paymentMethodType": "BankFasterPaymentsNew",
        "details": { "type": "FiatPaymentMethodBankDisplay", "accountNumber": "1234" },
        "accountHolderDetails": { "type": "Business", "nameLocal": "名前", "businessName": "Example Ltd" }
      }]
    }
    """

    let channel = try decode(NoahChannel.self, json)

    XCTAssertEqual(channel.paymentMethodType, "BankFasterPaymentsNew")
    XCTAssertEqual(channel.cryptoLimits?.minLimit, "12.5")
    XCTAssertEqual(channel.cryptoLimits?.maxLimit, "10000")
    XCTAssertEqual(channel.feeConfig?.fixed, "1")
    XCTAssertEqual(channel.feeConfig?.percentage, "0.5")
    XCTAssertEqual(channel.feeConfig?.fiatCurrency, "GBP")
    let holder = try XCTUnwrap(channel.paymentMethods?.first?.accountHolderDetails)
    XCTAssertNil(holder.name)
    XCTAssertEqual(holder.type, "Business")
    XCTAssertEqual(holder.nameLocal, "名前")
    XCTAssertEqual(holder.businessName, "Example Ltd")
  }

  func test_payoutQuoteBreakdown_decodesFixedAndVariableAmounts() throws {
    let item = try decode(
      NoahTransactionBreakdownItem.self,
      #"{ "type": "ChannelFee", "amount": "1.5", "fixedAmount": "1", "variableAmount": "0.5" }"#
    )

    XCTAssertEqual(item.fixedAmount, "1")
    XCTAssertEqual(item.variableAmount, "0.5")
  }

  func test_formNextStep_decodesKnownAndUnlistedStepTypes() throws {
    let known = try decode(NoahFormNextStep.self, #"{ "stepId": "Vop", "stepType": "DataEntry", "schema": {} }"#)
    let unlisted = try decode(NoahFormNextStep.self, #"{ "stepId": "Review", "stepType": "Review" }"#)

    XCTAssertEqual(known.stepType, .dataEntry)
    XCTAssertEqual(unlisted.stepType.rawValue, "Review")
    XCTAssertNotEqual(unlisted.stepType, .ack)
    XCTAssertNotEqual(unlisted.stepType, .dataEntry)
    XCTAssertEqual(try String(decoding: encoder.encode(NoahFormNextStepType.ack), as: UTF8.self), #""Ack""#)
    XCTAssertEqual(NoahFormNextStepType(rawValue: "Ack"), .ack)
    XCTAssertEqual("\(NoahFormNextStepType.dataEntry)", "DataEntry")
  }

  func test_payoutCondition_decodesANullDestinationAddress() throws {
    let condition = try decode(
      NoahDepositSourceTriggerCondition.self,
      #"{ "amountConditions": [], "cryptoCurrency": "USDC", "network": "eip155:1", "destinationAddress": null }"#
    )

    XCTAssertNil(condition.destinationAddress)
  }
}

// MARK: - Staging capture (SDK-305)

/// A response captured on 2026-12-21 from staging (`api.portalhq.dev`, Noah sandbox) through
/// connect-api's `/api/v3/clients/me/integrations/noah/payouts/channels` proxy, for USDC_TEST to
/// USD in the US. It is the whole response body, redacted: channel ids are placeholders, lists are
/// cut to their first two items, and each `formSchema` keeps only its first two properties.
extension NoahCodableTests {
  static let capturedGetPayoutChannels = #"""
  {"data":{"items":[{"calculated":{"feeBreakdown":[{"amount":"20.01","type":"ChannelFee"}],"totalFee":"20.01"},"country":"US","cryptoLimits":{"minLimit":"20.007043"},"feeConfig":{"fiatCurrency":"USD","fixed":"20","percentage":"0.15"},"fiatCurrency":"USD","formMetadata":{"contentHash":"5015b19b248a91abd09513aa6a292569490b9c5e6374f4bf0756dbcb53e82f5e"},"formSchema":{"$schema":"http://json-schema.org/draft-07/schema#","type":"object","properties":{"AccountHolderName":{"allOf":[{"if":{"properties":{"AccountHolderType":{"const":"Individual"}}},"then":{"properties":{"Name":{"properties":{"FirstName":{"errorMessage":"First name must be between 1 and 22 characters","maxLength":22,"minLength":1,"title":"First name","type":"string"},"LastName":{"errorMessage":"Last name must be between 1 and 22 characters","maxLength":22,"minLength":1,"title":"Last name","type":"string"}},"required":["FirstName","LastName"],"title":"Full name","type":"object","x-total-max-length":45,"x-validation-message":"Combined first and last name must not exceed 45 characters"}},"required":["Name"]}},{"if":{"properties":{"AccountHolderType":{"const":"Business"}}},"then":{"properties":{"Name":{"errorMessage":"Name must be between 3 and 50 characters","maxLength":50,"minLength":3,"title":"Business name","type":"string"}},"required":["Name"]}}],"properties":{"AccountHolderType":{"enum":["Individual","Business"],"title":"Account holder type","type":"string"}},"required":["AccountHolderType"],"title":"Account holder name","type":"object"},"BankDetails":{"properties":{"AccountNumber":{"maxLength":34,"minLength":1,"title":"Account number","type":"string"},"RoutingNumber":{"maxLength":9,"minLength":9,"title":"Routing number","type":"string"},"AccountType":{"enum":["Checking","Savings"],"title":"Account type","type":"string"}},"required":["AccountNumber","RoutingNumber"],"title":"Bank details","type":"object"}},"required":["AccountHolderName","BankDetails"]},"id":"00000000-0000-4000-8000-000000000001","limits":{"minLimit":"0"},"paymentMethodCategory":"Bank","paymentMethodType":"BankFedwire","processingSeconds":3600,"rate":"1"},{"calculated":{"feeBreakdown":[{"amount":"2.2","type":"ChannelFee"}],"totalFee":"2.2"},"country":"US","cryptoLimits":{"minLimit":"2.190772"},"feeConfig":{"fiatCurrency":"USD","fixed":"2.19","percentage":"0.15"},"fiatCurrency":"USD","formMetadata":{"contentHash":"d178699afe24f5f314132f89b63962f0427148d302f15942a555f5e350542a10"},"formSchema":{"$schema":"http://json-schema.org/draft-07/schema#","type":"object","properties":{"AccountHolderName":{"allOf":[{"if":{"properties":{"AccountHolderType":{"const":"Individual"}}},"then":{"properties":{"Name":{"properties":{"FirstName":{"errorMessage":"First name must be between 1 and 22 characters","maxLength":22,"minLength":1,"title":"First name","type":"string"},"LastName":{"errorMessage":"Last name must be between 1 and 22 characters","maxLength":22,"minLength":1,"title":"Last name","type":"string"}},"required":["FirstName","LastName"],"title":"Full name","type":"object","x-total-max-length":45,"x-validation-message":"Combined first and last name must not exceed 45 characters"}},"required":["Name"]}},{"if":{"properties":{"AccountHolderType":{"const":"Business"}}},"then":{"properties":{"Name":{"errorMessage":"Name must be between 3 and 50 characters","maxLength":50,"minLength":3,"title":"Business name","type":"string"}},"required":["Name"]}}],"properties":{"AccountHolderType":{"enum":["Individual","Business"],"title":"Account holder type","type":"string"}},"required":["AccountHolderType"],"title":"Account holder name","type":"object"},"BankDetails":{"properties":{"AccountNumber":{"maxLength":34,"minLength":1,"title":"Account number","type":"string"},"RoutingNumber":{"maxLength":9,"minLength":9,"title":"Routing number","type":"string"},"AccountType":{"enum":["Checking","Savings"],"title":"Account type","type":"string"}},"required":["AccountNumber","RoutingNumber"],"title":"Bank details","type":"object"}},"required":["AccountHolderName","BankDetails"]},"id":"00000000-0000-4000-8000-000000000002","limits":{"minLimit":"0"},"paymentMethodCategory":"Bank","paymentMethodType":"BankAch","processingSeconds":3600,"rate":"1"}]}}
  """#

  func test_capturedGetPayoutChannels_decodes() throws {
    let channels = try decode(NoahGetPayoutChannelsResponse.self, Self.capturedGetPayoutChannels).data.items

    XCTAssertEqual(channels.map(\.paymentMethodType), ["BankFedwire", "BankAch"])
    let channel = try XCTUnwrap(channels.first)
    XCTAssertEqual(channel.cryptoLimits?.minLimit, "20.007043")
    XCTAssertNil(channel.cryptoLimits?.maxLimit)
    XCTAssertEqual(channel.feeConfig?.fixed, "20")
    XCTAssertEqual(channel.feeConfig?.percentage, "0.15")
    XCTAssertEqual(channel.feeConfig?.fiatCurrency, "USD")
    XCTAssertEqual(channel.calculated?.totalFee, "20.01")
    XCTAssertEqual(channel.formSchema?["type"], AnyCodable("object"))
    XCTAssertEqual(channels[1].feeConfig?.fixed, "2.19")
  }
}
