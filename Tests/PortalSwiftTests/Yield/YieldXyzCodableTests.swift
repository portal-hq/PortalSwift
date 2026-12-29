//
//  YieldXyzCodableTests.swift
//  PortalSwiftTests
//

import AnyCodable
@testable import PortalSwift
import XCTest

final class YieldXyzCodableTests: XCTestCase {
  let decoder = JSONDecoder()
  let encoder = JSONEncoder()

  func test_getYieldsResponse_decodesLendingYieldSource() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "items": [
            {
              "id": "ethereum-sepolia-link-aave-v3-lending",
              "network": "eip155:11155111",
              "inputTokens": [
                {
                  "symbol": "LINK",
                  "name": "LINK",
                  "decimals": 18,
                  "network": "eip155:11155111",
                  "address": "0xf8Fb3713D459D7C1018BD0A49D19b4C44290EBE5",
                  "isPoints": false
                }
              ],
              "outputToken": {
                "symbol": "aEthLINK",
                "name": "Aave Ethereum LINK",
                "decimals": 18,
                "network": "eip155:11155111",
                "address": "0x3FfAf50D4F4E96eB78f2407c090b72e86eCaed24",
                "isPoints": false
              },
              "token": {
                "symbol": "LINK",
                "name": "LINK",
                "decimals": 18,
                "network": "eip155:11155111",
                "address": "0xf8Fb3713D459D7C1018BD0A49D19b4C44290EBE5",
                "isPoints": false
              },
              "rewardRate": {
                "total": 6.478416940285867,
                "rateType": "APY",
                "components": [
                  {
                    "rate": 6.478416940285867,
                    "rateType": "APY",
                    "token": {
                      "symbol": "LINK",
                      "name": "LINK",
                      "decimals": 18,
                      "network": "eip155:11155111",
                      "address": "0xf8Fb3713D459D7C1018BD0A49D19b4C44290EBE5",
                      "isPoints": false
                    },
                    "yieldSource": "lending",
                    "description": "Earn lending rewards by supplying LINK"
                  }
                ]
              },
              "status": { "enter": true, "exit": true },
              "metadata": {
                "name": "Aave v3 LINK Lending",
                "logoURI": "https://assets.stakek.it/tokens/link.svg",
                "description": "Lend your LINK with Aave v3",
                "documentation": "https://docs.yield.xyz/docs/aave-lending",
                "underMaintenance": false,
                "deprecated": false,
                "supportedStandards": []
              },
              "mechanics": {
                "type": "lending",
                "requiresValidatorSelection": false,
                "rewardSchedule": "block",
                "rewardClaiming": "auto",
                "gasFeeToken": {
                  "symbol": "ETH",
                  "name": "Ethereum",
                  "decimals": 18,
                  "network": "eip155:11155111",
                  "isPoints": false
                },
                "entryLimits": { "minimum": "0", "maximum": null },
                "supportsLedgerWalletApi": true,
                "arguments": {
                  "enter": { "fields": [] },
                  "exit": { "fields": [] }
                },
                "possibleFeeTakingMechanisms": {
                  "depositFee": true,
                  "managementFee": true,
                  "performanceFee": true,
                  "validatorRebates": false
                }
              },
              "providerId": "aave",
              "tags": ["lending"]
            }
          ],
          "limit": 10,
          "offset": 0,
          "total": 1
        }
      }
    }
    """.data(using: .utf8)!

    let decoded = try decoder.decode(YieldXyzGetYieldsResponse.self, from: json)

    XCTAssertEqual(decoded.data?.rawResponse.items.count, 1)
    XCTAssertEqual(
      decoded.data?.rawResponse.items.first?.rewardRate.components.first?.yieldSource,
      .lending
    )
  }
}

// MARK: - Shapes from connect-api's schema (SDK-305)

extension YieldXyzCodableTests {
  private static let token = #"{ "symbol": "ETH", "name": "Ethereum", "decimals": 18, "network": "eip155:1" }"#

  /// One opportunity, with `extra` spliced in after `providerId`.
  private static func opportunity(id: String, arguments: String, entryLimits: String, extra: String) -> String {
    """
    {
      "id": "\(id)",
      "network": "ethereum",
      "inputTokens": [\(token)],
      "token": \(token),
      "rewardRate": { "total": 3.1, "rateType": "APR", "components": [] },
      "status": { "enter": true, "exit": false },
      "metadata": {
        "name": "Opportunity", "logoURI": "", "description": "", "documentation": "",
        "underMaintenance": false, "deprecated": false, "supportedStandards": [], "supportsCampaigns": true
      },
      "mechanics": {
        "type": "staking",
        "requiresValidatorSelection": true,
        "rewardSchedule": "day",
        "rewardClaiming": "auto",
        "gasFeeToken": \(token),
        "entryLimits": \(entryLimits),
        "supportsLedgerWalletApi": false,
        "arguments": \(arguments),
        "possibleFeeTakingMechanisms": { "depositFee": false, "managementFee": false, "performanceFee": false, "validatorRebates": false }
      },
      "providerId": "provider"\(extra)
    }
    """
  }

  func test_getYieldsResponse_decodesOpportunitiesWithoutOutputTokenTagsOrArguments() throws {
    let withNewFields = Self.opportunity(
      id: "with-new-fields",
      arguments: """
      { "enter": { "fields": [
        { "name": "amount", "type": "string", "label": "Amount", "default": "1" },
        { "name": "validatorAddress", "type": "address", "label": "Validator", "default": { "address": "0xvalidator" } },
        { "name": "providerId", "type": "string", "label": "Provider", "default": null }
      ] } }
      """,
      entryLimits: #"{ "minimum": "0.1", "maximum": null, "subsequentMinimum": "0.01" }"#,
      extra: """
      ,
      "tokens": [{ "symbol": "USDC", "name": "USD Coin", "network": "eip155:1", "address": "0xusdc", "coinGeckoId": "usd-coin" }],
      "prime": true,
      "chainId": "1",
      "state": { "capacity": "1000" },
      "risk": { "score": 2 },
      "executionContracts": { "deposit": "0xvault" },
      "investmentSchedule": { "frequency": "daily" },
      "curator": { "name": "Curator" },
      "feeConfigurations": [{ "id": "fee-1", "depositFee": 0.1 }]
      """
    )
    let withoutAnything = Self.opportunity(
      id: "minimal",
      arguments: "{}",
      entryLimits: #"{ "minimum": null, "maximum": null, "subsequentMinimum": null }"#,
      extra: ""
    )
    let json = """
    { "data": { "rawResponse": { "items": [\(withNewFields), \(withoutAnything)], "limit": 2, "offset": 0, "total": 2 } } }
    """

    let items = try XCTUnwrap(decoder.decode(YieldXyzGetYieldsResponse.self, from: Data(json.utf8)).data?.rawResponse.items)

    let full = items[0]
    XCTAssertNil(full.outputToken)
    XCTAssertNil(full.tags)
    XCTAssertEqual(full.tokens?.first?.network, "eip155:1")
    XCTAssertEqual(full.tokens?.first?.coinGeckoId, "usd-coin")
    XCTAssertEqual(full.prime, true)
    XCTAssertEqual(full.chainId, "1")
    XCTAssertEqual(full.state?["capacity"], AnyCodable("1000"))
    XCTAssertEqual(full.risk?["score"]?.value as? Int, 2)
    XCTAssertEqual(full.executionContracts?["deposit"], AnyCodable("0xvault"))
    XCTAssertEqual(full.investmentSchedule?["frequency"], AnyCodable("daily"))
    XCTAssertEqual(full.curator?["name"], AnyCodable("Curator"))
    XCTAssertEqual(full.feeConfigurations?.first?["id"], AnyCodable("fee-1"))
    XCTAssertEqual(full.metadata.supportsCampaigns, true)
    XCTAssertEqual(full.mechanics.entryLimits.subsequentMinimum, "0.01")
    let fields = try XCTUnwrap(full.mechanics.arguments.enter?.fields)
    XCTAssertEqual(fields[0].default, AnyCodable("1"))
    XCTAssertEqual((fields[1].default?.value as? [String: Any])?["address"] as? String, "0xvalidator")
    XCTAssertNil(fields[2].default)
    XCTAssertNil(full.mechanics.arguments.exit)

    let minimal = items[1]
    XCTAssertNil(minimal.outputToken)
    XCTAssertNil(minimal.tags)
    XCTAssertNil(minimal.tokens)
    XCTAssertNil(minimal.mechanics.arguments.enter)
    XCTAssertNil(minimal.mechanics.arguments.exit)
    XCTAssertNil(minimal.mechanics.entryLimits.subsequentMinimum)
  }

  func test_getBalancesResponse_decodesNewFieldsAndStructuredErrors() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "items": [{
            "yieldId": "ethereum-eth-lido-staking",
            "balances": [{
              "address": "0xowner",
              "type": "active",
              "amount": "1.5",
              "amountRaw": "1500000000000000000",
              "date": null,
              "pendingActions": [],
              "token": { "symbol": "ETH", "name": "Ethereum", "network": "eip155:1" },
              "isEarning": true,
              "feeConfigurationId": "fee-1",
              "priceRange": { "lower": "1", "upper": "2" },
              "tokenId": "42",
              "shareAmount": "1.4",
              "shareAmountRaw": "1400000000000000000",
              "shareToken": { "symbol": "stETH", "name": "Lido Staked ETH", "address": "0xsteth", "decimals": 18 }
            }],
            "rewardRate": { "total": 3.1, "rateType": "APR", "components": [] },
            "outputTokenBalance": {
              "address": "0xowner",
              "type": "active",
              "amount": "1.4",
              "amountRaw": "1400000000000000000",
              "date": null,
              "pendingActions": [],
              "token": { "symbol": "ETH", "name": "Ethereum" },
              "isEarning": true
            }
          }],
          "errors": [{ "yieldId": "ethereum-eth-rocketpool-staking", "error": "Provider unavailable" }]
        }
      }
    }
    """

    let rawResponse = try XCTUnwrap(decoder.decode(YieldXyzGetBalancesResponse.self, from: Data(json.utf8)).data?.rawResponse)

    let item = try XCTUnwrap(rawResponse.items.first)
    XCTAssertEqual(item.rewardRate?.total, 3.1)
    let outputTokenBalance = try XCTUnwrap(item.outputTokenBalance)
    XCTAssertEqual(outputTokenBalance.amount, "1.4")
    XCTAssertEqual(outputTokenBalance.token.symbol, "ETH")
    XCTAssertNil(outputTokenBalance.token.address)
    XCTAssertNil(outputTokenBalance.token.decimals)
    XCTAssertNil(outputTokenBalance.token.network)
    let balance = try XCTUnwrap(item.balances.first)
    XCTAssertNil(balance.token.address)
    XCTAssertEqual(balance.feeConfigurationId, "fee-1")
    XCTAssertEqual(balance.priceRange?["upper"], AnyCodable("2"))
    XCTAssertEqual(balance.tokenId, "42")
    XCTAssertEqual(balance.shareAmount, "1.4")
    XCTAssertEqual(balance.shareAmountRaw, "1400000000000000000")
    XCTAssertEqual(balance.shareToken?.address, "0xsteth")
    XCTAssertEqual(rawResponse.errors.count, 1)
    XCTAssertEqual(rawResponse.errors.first?.yieldId, "ethereum-eth-rocketpool-staking")
    XCTAssertEqual(rawResponse.errors.first?.error, "Provider unavailable")
  }

  // MARK: unsignedTransaction

  /// `unsignedTransaction` values as they appear in JSON, with `nil` meaning the key is left out.
  private static let unsignedTransactionCases: [(json: String?, expected: String?)] = [
    (#"{ "serialized": "AQAB/+==", "nested": { "b": 2, "a": 1 }, "feePayer": "payer" }"#, #"{"feePayer":"payer","nested":{"a":1,"b":2},"serialized":"AQAB/+=="}"#),
    (#""0x02f8""#, "0x02f8"),
    ("null", nil),
    (nil, nil)
  ]

  private static func transactionJSON(unsignedTransaction: String?) -> String {
    let unsigned = unsignedTransaction.map { #", "unsignedTransaction": \#($0)"# } ?? ""
    return """
    {
      "id": "tx-1", "title": "Stake", "network": "solana", "status": "CREATED", "type": "STAKE",
      "hash": null, "createdAt": "2026-12-01T00:00:00Z", "broadcastedAt": null, "signedTransaction": null,
      "stepIndex": 0, "gasEstimate": null\(unsigned)
    }
    """
  }

  func test_actionTransaction_decodesUnsignedTransactionAsStringObjectOrNull() throws {
    for testCase in Self.unsignedTransactionCases {
      let json = """
      {
        "data": {
          "rawResponse": {
            "id": "action-1", "intent": "enter", "type": "STAKE", "yieldId": "solana-sol-native-staking",
            "address": "payer", "amount": "1", "amountRaw": "1000000000", "amountUsd": null,
            "transactions": [\(Self.transactionJSON(unsignedTransaction: testCase.json))],
            "executionPattern": "synchronous", "rawArguments": null,
            "createdAt": "2026-12-01T00:00:00Z", "completedAt": null, "status": "CREATED"
          }
        }
      }
      """

      let transaction = try XCTUnwrap(decoder.decode(YieldXyzEnterYieldResponse.self, from: Data(json.utf8)).data?.rawResponse.transactions.first)

      XCTAssertEqual(transaction.unsignedTransaction, testCase.expected, "for \(testCase.json ?? "absent")")
      let reDecoded = try decoder.decode(YieldXyzActionTransaction.self, from: encoder.encode(transaction))
      XCTAssertEqual(reDecoded.unsignedTransaction, transaction.unsignedTransaction)
      XCTAssertEqual(reDecoded.id, transaction.id)
      XCTAssertEqual(reDecoded.stepIndex, transaction.stepIndex)
    }
  }

  func test_getAndTrackTransaction_decodeUnsignedTransactionAsStringObjectOrNull() throws {
    for testCase in Self.unsignedTransactionCases {
      let json = """
      { "data": { "rawResponse": \(Self.transactionJSON(unsignedTransaction: testCase.json)) } }
      """

      let fetched = try XCTUnwrap(decoder.decode(YieldXyzGetTransactionResponse.self, from: Data(json.utf8)).data?.rawResponse)
      let tracked = try XCTUnwrap(decoder.decode(YieldXyzTrackTransactionResponse.self, from: Data(json.utf8)).data?.rawResponse)

      XCTAssertEqual(fetched.unsignedTransaction, testCase.expected, "for \(testCase.json ?? "absent")")
      XCTAssertEqual(tracked.unsignedTransaction, testCase.expected, "for \(testCase.json ?? "absent")")
      XCTAssertEqual(try decoder.decode(YieldXyzGetTransactionRawResponse.self, from: encoder.encode(fetched)).unsignedTransaction, fetched.unsignedTransaction)
      XCTAssertEqual(try decoder.decode(YieldXyzTrackTransactionRawResponse.self, from: encoder.encode(tracked)).unsignedTransaction, tracked.unsignedTransaction)
    }
  }

  func test_unsignedTransactionObject_parsesBackToTheSameObject() throws {
    let object = #"{ "serialized": "AQAB/+==", "nested": { "b": 2, "a": 1 }, "feePayer": "payer" }"#
    let json = """
    { "data": { "rawResponse": \(Self.transactionJSON(unsignedTransaction: object)) } }
    """

    let unsigned = try XCTUnwrap(decoder.decode(YieldXyzGetTransactionResponse.self, from: Data(json.utf8)).data?.rawResponse.unsignedTransaction)

    let parsed = try JSONSerialization.jsonObject(with: Data(unsigned.utf8)) as? NSDictionary
    let original = try JSONSerialization.jsonObject(with: Data(object.utf8)) as? NSDictionary
    XCTAssertEqual(parsed, original)
  }

  /// An object is re-encoded, so a number can change form. This pins what callers get.
  func test_unsignedTransactionObject_reencodesNumbers() throws {
    let object = #"{ "fee": 0.5, "amount": 1.0, "nonce": 18446744073709551615, "big": 123456789012345678901234567890 }"#
    let json = """
    { "data": { "rawResponse": \(Self.transactionJSON(unsignedTransaction: object)) } }
    """

    let unsigned = try XCTUnwrap(decoder.decode(YieldXyzGetTransactionResponse.self, from: Data(json.utf8)).data?.rawResponse.unsignedTransaction)

    let parsed = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(unsigned.utf8)) as? [String: NSNumber])
    XCTAssertEqual(parsed["fee"]?.doubleValue, 0.5)
    // `1.0` is written as `1`.
    XCTAssertTrue(unsigned.contains(#""amount":1,"#), unsigned)
    // A 64-bit integer stays exact.
    XCTAssertTrue(unsigned.contains(#""nonce":18446744073709551615"#), unsigned)
    // A larger integer loses precision.
    XCTAssertFalse(unsigned.contains("123456789012345678901234567890"), unsigned)
    XCTAssertEqual(parsed["big"]?.doubleValue, 1.2345678901234568e29)
  }
}

// MARK: - Staging capture (SDK-305)

/// A response captured on 2026-12-21 from staging (`api.portalhq.dev`) through connect-api's
/// `/api/v3/clients/me/integrations/yield-xyz/yields?limit=2` proxy. It is the whole response
/// body, redacted: lists are cut to their first two items (it holds only public catalog data).
extension YieldXyzCodableTests {
  static let capturedGetYields = #"""
  {"data":{"rawResponse":{"items":[{"id":"ethereum-DAI-morpho-aave-lending","network":"eip155:1","inputTokens":[{"address":"0x6B175474E89094C44Da98b954EedeAC495271d0F","symbol":"DAI","name":"Dai Stablecoin","decimals":18,"logoURI":"https://assets.stakek.it/tokens/dai.svg","network":"eip155:1","isPoints":false}],"token":{"address":"0x6B175474E89094C44Da98b954EedeAC495271d0F","symbol":"DAI","name":"Dai Stablecoin","decimals":18,"logoURI":"https://assets.stakek.it/tokens/dai.svg","network":"eip155:1","isPoints":false},"tokens":[{"address":"0x6B175474E89094C44Da98b954EedeAC495271d0F","symbol":"DAI","name":"Dai Stablecoin","decimals":18,"logoURI":"https://assets.stakek.it/tokens/dai.svg","network":"eip155:1","isPoints":false}],"rewardRate":{"total":0.02631581354806367,"rateType":"APY","components":[{"rate":0.02631581354806367,"rateType":"APY","token":{"address":"0x6B175474E89094C44Da98b954EedeAC495271d0F","symbol":"DAI","name":"Dai Stablecoin","decimals":18,"logoURI":"https://assets.stakek.it/tokens/dai.svg","network":"eip155:1","isPoints":false},"yieldSource":"lending","description":"Earn lending rewards by supplying DAI"}]},"status":{"enter":false,"exit":true},"metadata":{"name":"Morpho Aave DAI Lending","description":"Stake your DAI with Morpho Aave","documentation":"https://docs.yield.xyz/docs/morpho","logoURI":"https://assets.stakek.it/tokens/dai.svg","underMaintenance":false,"deprecated":false,"supportedStandards":[],"supportsCampaigns":false},"mechanics":{"type":"lending","requiresValidatorSelection":false,"rewardSchedule":"block","rewardClaiming":"auto","gasFeeToken":{"symbol":"ETH","name":"Ethereum","decimals":18,"logoURI":"https://assets.stakek.it/tokens/eth.svg","coinGeckoId":"ethereum","network":"eip155:1","isPoints":false},"entryLimits":{"minimum":"0","maximum":null,"subsequentMinimum":null},"supportsLedgerWalletApi":true,"arguments":{"enter":{"fields":[{"name":"amount","type":"string","label":"Amount","description":"Amount in human-readable token units (e.g. \"1.500000\" for 1.5 USDC with 6 decimals, \"0.01\" for 0.01 ETH with 18 decimals). Do not use smallest denomination (wei, satoshi, etc.). Precision up to the token's decimal places is supported.","required":true,"placeholder":"0.0","minimum":"0","maximum":null,"isArray":false}]},"exit":{"fields":[{"name":"amount","type":"string","label":"Amount","description":"Amount in human-readable token units (e.g. \"1.500000\" for 1.5 USDC with 6 decimals, \"0.01\" for 0.01 ETH with 18 decimals). Do not use smallest denomination (wei, satoshi, etc.). Precision up to the token's decimal places is supported.","required":true,"placeholder":"0.0","minimum":"0","maximum":null,"isArray":false}]}},"possibleFeeTakingMechanisms":{"depositFee":false,"managementFee":false,"performanceFee":false,"validatorRebates":false}},"providerId":"morpho-aave","prime":false,"outputToken":{"address":"0x028171bca77440897b824ca71d1c56cac55b68a3","symbol":"ADAI","name":"Aave DAI","decimals":18,"logoURI":"https://assets.stakek.it/tokens/adai.svg","network":"eip155:1","isPoints":false},"chainId":"1","tags":["lending","DAI"]},{"id":"ethereum-WETH-morpho-aave-lending","network":"eip155:1","inputTokens":[{"address":"0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2","symbol":"WETH","name":"Wrapped Ether","decimals":18,"logoURI":"https://assets.stakek.it/tokens/weth.svg","network":"eip155:1","isPoints":false}],"token":{"address":"0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2","symbol":"WETH","name":"Wrapped Ether","decimals":18,"logoURI":"https://assets.stakek.it/tokens/weth.svg","network":"eip155:1","isPoints":false},"tokens":[{"address":"0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2","symbol":"WETH","name":"Wrapped Ether","decimals":18,"logoURI":"https://assets.stakek.it/tokens/weth.svg","network":"eip155:1","isPoints":false}],"rewardRate":{"total":1.2604325532183935e-06,"rateType":"APY","components":[{"rate":1.2604325532183935e-06,"rateType":"APY","token":{"address":"0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2","symbol":"WETH","name":"Wrapped Ether","decimals":18,"logoURI":"https://assets.stakek.it/tokens/weth.svg","network":"eip155:1","isPoints":false},"yieldSource":"lending","description":"Earn lending rewards by supplying WETH"}]},"status":{"enter":false,"exit":true},"metadata":{"name":"Morpho Aave WETH Lending","description":"Stake your WETH with Morpho Aave","documentation":"https://docs.yield.xyz/docs/morpho","logoURI":"https://assets.stakek.it/tokens/weth.svg","underMaintenance":false,"deprecated":false,"supportedStandards":[],"supportsCampaigns":false},"mechanics":{"type":"lending","requiresValidatorSelection":false,"rewardSchedule":"block","rewardClaiming":"auto","gasFeeToken":{"symbol":"ETH","name":"Ethereum","decimals":18,"logoURI":"https://assets.stakek.it/tokens/eth.svg","coinGeckoId":"ethereum","network":"eip155:1","isPoints":false},"entryLimits":{"minimum":"0","maximum":null,"subsequentMinimum":null},"supportsLedgerWalletApi":true,"arguments":{"enter":{"fields":[{"name":"amount","type":"string","label":"Amount","description":"Amount in human-readable token units (e.g. \"1.500000\" for 1.5 USDC with 6 decimals, \"0.01\" for 0.01 ETH with 18 decimals). Do not use smallest denomination (wei, satoshi, etc.). Precision up to the token's decimal places is supported.","required":true,"placeholder":"0.0","minimum":"0","maximum":null,"isArray":false}]},"exit":{"fields":[{"name":"amount","type":"string","label":"Amount","description":"Amount in human-readable token units (e.g. \"1.500000\" for 1.5 USDC with 6 decimals, \"0.01\" for 0.01 ETH with 18 decimals). Do not use smallest denomination (wei, satoshi, etc.). Precision up to the token's decimal places is supported.","required":true,"placeholder":"0.0","minimum":"0","maximum":null,"isArray":false}]}},"possibleFeeTakingMechanisms":{"depositFee":false,"managementFee":false,"performanceFee":false,"validatorRebates":false}},"providerId":"morpho-aave","prime":false,"outputToken":{"address":"0x030ba81f1c18d280636f32af80b9aad02cf0854e","symbol":"AWETH","name":"Aave WETH","decimals":18,"logoURI":"https://assets.stakek.it/tokens/aweth.svg","network":"eip155:1","isPoints":false},"chainId":"1","tags":["lending","WETH"]}],"total":3421,"offset":0,"limit":2}}}
  """#

  func test_capturedGetYields_decodes() throws {
    let rawResponse = try XCTUnwrap(decoder.decode(YieldXyzGetYieldsResponse.self, from: Data(Self.capturedGetYields.utf8)).data?.rawResponse)

    XCTAssertEqual(rawResponse.items.map(\.id), ["ethereum-DAI-morpho-aave-lending", "ethereum-WETH-morpho-aave-lending"])
    let opportunity = try XCTUnwrap(rawResponse.items.first)
    XCTAssertEqual(opportunity.outputToken?.symbol, "ADAI")
    XCTAssertEqual(opportunity.tokens?.map(\.symbol), ["DAI"])
    XCTAssertEqual(opportunity.tokens?.first?.network, "eip155:1")
    XCTAssertEqual(opportunity.prime, false)
    XCTAssertEqual(opportunity.chainId, "1")
    XCTAssertEqual(opportunity.tags, ["lending", "DAI"])
    XCTAssertEqual(opportunity.metadata.supportsCampaigns, false)
    XCTAssertNil(opportunity.mechanics.entryLimits.subsequentMinimum)
    XCTAssertNil(opportunity.mechanics.gasFeeToken.address)
    let enterField = try XCTUnwrap(opportunity.mechanics.arguments.enter?.fields.first)
    XCTAssertEqual(enterField.name, .amount)
    XCTAssertNil(enterField.default)
    XCTAssertNotNil(opportunity.mechanics.arguments.exit)
  }
}
