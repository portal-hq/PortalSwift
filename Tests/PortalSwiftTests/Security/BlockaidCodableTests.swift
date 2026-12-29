//
//  BlockaidCodableTests.swift
//  PortalSwiftTests
//
//  Created by Ahmed Ragab
//

import AnyCodable
@testable import PortalSwift
import XCTest

final class BlockaidCodableTests: XCTestCase {
  let encoder = JSONEncoder()
  let decoder = JSONDecoder()

  // MARK: - EVM Request Tests

  func test_blockaidScanEVMRequest_encodesAndDecodesCorrectly() throws {
    let request = BlockaidScanEVMRequest.stub()

    let data = try encoder.encode(request)
    let decoded = try decoder.decode(BlockaidScanEVMRequest.self, from: data)

    XCTAssertEqual(decoded.chain, request.chain)
    XCTAssertEqual(decoded.data.from, request.data.from)
  }

  func test_blockaidScanEVMRequest_withAllOptions() throws {
    let request = BlockaidScanEVMRequest(
      chain: "eip155:1",
      metadata: BlockaidScanEVMMetadata(domain: "https://test.com"),
      data: BlockaidScanEVMTransactionData(
        from: "0x123",
        to: "0x456",
        data: "0xabcd",
        value: "0x1000",
        gas: "21000",
        gasPrice: "20000000000"
      ),
      options: [.simulation, .validation, .gasEstimation],
      block: "12345678"
    )

    let data = try encoder.encode(request)
    let decoded = try decoder.decode(BlockaidScanEVMRequest.self, from: data)

    XCTAssertEqual(decoded.options?.count, 3)
    XCTAssertEqual(decoded.block, "12345678")
    XCTAssertEqual(decoded.metadata?.domain, "https://test.com")
  }

  // MARK: - EVM Response Tests

  func test_blockaidScanEVMResponse_decodesValidationResponse() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "validation": {
            "status": "Success",
            "result_type": "Malicious",
            "classification": "known_malicious",
            "reason": "raw_ether_transfer",
            "description": "Transfers to known malicious address",
            "features": [{
              "type": "Malicious",
              "feature_id": "KNOWN_MALICIOUS_ADDRESS",
              "description": "Known malicious"
            }]
          },
          "block": "21211118",
          "chain": "eip155:1"
        }
      }
    }
    """.data(using: .utf8)!

    let decoded = try decoder.decode(BlockaidScanEVMResponse.self, from: json)

    XCTAssertEqual(decoded.data?.rawResponse.validation?.resultType, "Malicious")
    XCTAssertEqual(decoded.data?.rawResponse.validation?.features?.count, 1)
    XCTAssertEqual(decoded.data?.rawResponse.chain, "eip155:1")
  }

  func test_blockaidScanEVMResponse_decodesFullSimulation() throws {
    let response = BlockaidScanEVMResponse.stub(
      data: .stub(rawResponse: .stub(
        simulation: .stub(status: "Success")
      ))
    )

    let data = try encoder.encode(response)
    let decoded = try decoder.decode(BlockaidScanEVMResponse.self, from: data)

    XCTAssertNotNil(decoded.data?.rawResponse.simulation)
    XCTAssertEqual(decoded.data?.rawResponse.simulation?.status, "Success")
  }

  // MARK: - Solana Request Tests

  func test_blockaidScanSolanaRequest_encodesAndDecodesCorrectly() throws {
    let request = BlockaidScanSolanaRequest.stub()

    let data = try encoder.encode(request)
    let decoded = try decoder.decode(BlockaidScanSolanaRequest.self, from: data)

    XCTAssertEqual(decoded.accountAddress, request.accountAddress)
    XCTAssertEqual(decoded.transactions.count, request.transactions.count)
  }

  func test_blockaidScanSolanaRequest_withMultipleTransactions() throws {
    let request = BlockaidScanSolanaRequest(
      accountAddress: "86xCnPeV69n6t3DnyGvkKobf9FdN2H9oiVDdaMpo2MMY",
      transactions: ["tx1", "tx2", "tx3"],
      metadata: BlockaidScanSolanaMetadata(url: "https://test.com"),
      encoding: .base58,
      chain: "solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp",
      options: [.simulation, .validation],
      method: "signAndSendTransaction"
    )

    let data = try encoder.encode(request)
    let decoded = try decoder.decode(BlockaidScanSolanaRequest.self, from: data)

    XCTAssertEqual(decoded.transactions.count, 3)
    XCTAssertEqual(decoded.encoding, .base58)
  }

  // MARK: - Solana Response Tests

  func test_blockaidScanSolanaResponse_decodesWithExtendedFeatures() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "encoding": "base58",
          "status": "SUCCESS",
          "result": {
            "validation": {
              "result_type": "Malicious",
              "reason": "transfer_farming",
              "features": ["Known malicious"],
              "extended_features": [{
                "type": "Malicious",
                "feature_id": "KNOWN_MALICIOUS_ADDRESS",
                "description": "Malicious activity"
              }]
            }
          }
        }
      }
    }
    """.data(using: .utf8)!

    let decoded = try decoder.decode(BlockaidScanSolanaResponse.self, from: json)

    XCTAssertEqual(decoded.data?.rawResponse.result?.validation?.resultType, "Malicious")
    XCTAssertEqual(decoded.data?.rawResponse.result?.validation?.extendedFeatures?.count, 1)
  }

  // MARK: - Address Request Tests

  func test_blockaidScanAddressRequest_encodesAndDecodesCorrectly() throws {
    let request = BlockaidScanAddressRequest.stub()

    let data = try encoder.encode(request)
    let decoded = try decoder.decode(BlockaidScanAddressRequest.self, from: data)

    XCTAssertEqual(decoded.address, request.address)
    XCTAssertEqual(decoded.chain, request.chain)
  }

  func test_blockaidScanAddressRequest_withMetadata() throws {
    let request = BlockaidScanAddressRequest(
      address: "0x123",
      chain: "eip155:1",
      metadata: BlockaidScanAddressMetadata(domain: "https://test.com")
    )

    let data = try encoder.encode(request)
    let decoded = try decoder.decode(BlockaidScanAddressRequest.self, from: data)

    XCTAssertEqual(decoded.metadata?.domain, "https://test.com")
  }

  // MARK: - Address Response Tests

  func test_blockaidScanAddressResponse_decodesEVMFeatures() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "result_type": "Malicious",
          "features": [{
            "type": "Malicious",
            "feature_id": "KNOWN_MALICIOUS",
            "description": "Known malicious"
          }]
        }
      }
    }
    """.data(using: .utf8)!

    let decoded = try decoder.decode(BlockaidScanAddressResponse.self, from: json)

    XCTAssertEqual(decoded.data?.rawResponse.resultType, "Malicious")
    XCTAssertEqual(decoded.data?.rawResponse.features?.count, 1)
  }

  // MARK: - Tokens Request Tests

  func test_blockaidScanTokensRequest_encodesAndDecodesCorrectly() throws {
    let request = BlockaidScanTokensRequest.stub()

    let data = try encoder.encode(request)
    let decoded = try decoder.decode(BlockaidScanTokensRequest.self, from: data)

    XCTAssertEqual(decoded.chain, request.chain)
    XCTAssertEqual(decoded.tokens.count, request.tokens.count)
  }

  // MARK: - Tokens Response Tests

  func test_blockaidScanTokensResponse_decodesMultipleResults() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "results": {
            "0xtoken1": {
              "result_type": "Benign",
              "chain": "eip155:1",
              "address": "0xtoken1"
            },
            "0xtoken2": {
              "result_type": "Malicious",
              "malicious_score": "1.0",
              "chain": "eip155:1",
              "address": "0xtoken2"
            }
          }
        }
      }
    }
    """.data(using: .utf8)!

    let decoded = try decoder.decode(BlockaidScanTokensResponse.self, from: json)

    XCTAssertEqual(decoded.data?.rawResponse.results.count, 2)
    XCTAssertEqual(decoded.data?.rawResponse.results["0xtoken1"]?.resultType, "Benign")
    XCTAssertEqual(decoded.data?.rawResponse.results["0xtoken2"]?.resultType, "Malicious")
  }

  // MARK: - URL Request Tests

  func test_blockaidScanURLRequest_encodesAndDecodesCorrectly() throws {
    let request = BlockaidScanURLRequest.stub()

    let data = try encoder.encode(request)
    let decoded = try decoder.decode(BlockaidScanURLRequest.self, from: data)

    XCTAssertEqual(decoded.url, request.url)
  }

  func test_blockaidScanURLRequest_withCatalogMetadata() throws {
    let request = BlockaidScanURLRequest(
      url: "https://app.uniswap.org",
      metadata: BlockaidScanURLMetadata(type: .catalog)
    )

    let data = try encoder.encode(request)
    let decoded = try decoder.decode(BlockaidScanURLRequest.self, from: data)

    XCTAssertEqual(decoded.metadata?.type, .catalog)
  }

  // MARK: - URL Response Tests

  func test_blockaidScanURLResponse_decodesHitStatus() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "status": "hit",
          "url": "https://app.uniswap.org",
          "is_reachable": true,
          "is_web3_site": true,
          "is_malicious": false,
          "malicious_score": 0
        }
      }
    }
    """.data(using: .utf8)!

    let decoded = try decoder.decode(BlockaidScanURLResponse.self, from: json)

    XCTAssertEqual(decoded.data?.rawResponse.status, "hit")
    XCTAssertEqual(decoded.data?.rawResponse.isMalicious, false)
    XCTAssertEqual(decoded.data?.rawResponse.isWeb3Site, true)
  }

  func test_blockaidScanURLResponse_decodesMissStatus() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "status": "miss"
        }
      }
    }
    """.data(using: .utf8)!

    let decoded = try decoder.decode(BlockaidScanURLResponse.self, from: json)

    XCTAssertEqual(decoded.data?.rawResponse.status, "miss")
  }
}

// MARK: - Response shapes from connect-api's schema (SDK-305)

extension BlockaidCodableTests {
  private func decode<T: Decodable>(_: T.Type, _ json: String) throws -> T {
    try decoder.decode(T.self, from: Data(json.utf8))
  }

  /// Asserts that `data` and `json` hold the same JSON value, whatever the key order.
  private func assertSameJSON(_ data: Data, _ json: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let actual = try JSONSerialization.jsonObject(with: data) as? NSDictionary
    let expected = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary
    XCTAssertNotNil(actual, file: file, line: line)
    XCTAssertEqual(actual, expected, file: file, line: line)
  }

  // MARK: EVM

  func test_blockaidScanEVMResponse_decodesErrorValidationAndFailedSimulation() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "validation": {
            "status": "Success",
            "result_type": "Error",
            "features": [],
            "error": "Validation could not be completed"
          },
          "simulation": {
            "status": "Error",
            "error": "execution reverted",
            "error_details": { "code": 3, "message": "transfer amount exceeds balance" },
            "description": "The transaction reverts"
          },
          "block": "21211118",
          "chain": "eip155:1"
        }
      }
    }
    """

    let rawResponse = try XCTUnwrap(decode(BlockaidScanEVMResponse.self, json).data?.rawResponse)

    XCTAssertEqual(rawResponse.validation?.resultType, "Error")
    XCTAssertEqual(rawResponse.validation?.error, "Validation could not be completed")
    let simulation = try XCTUnwrap(rawResponse.simulation)
    XCTAssertEqual(simulation.status, "Error")
    XCTAssertEqual(simulation.error, "execution reverted")
    XCTAssertEqual(simulation.errorDetails?["code"]?.value as? Int, 3)
    XCTAssertEqual(simulation.errorDetails?["message"]?.value as? String, "transfer amount exceeds balance")
    XCTAssertEqual(simulation.description, "The transaction reverts")
    XCTAssertNil(simulation.assetsDiffs)
    XCTAssertNil(simulation.accountSummary)
  }

  func test_blockaidScanEVMResponse_decodesFeatureEntityAsObjectOrString() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "validation": {
            "status": "Success",
            "result_type": "Warning",
            "features": [
              { "type": "Info", "feature_id": "KNOWN_PROTOCOL", "description": "Known protocol", "entity": { "name": "Uniswap", "type": "protocol" } },
              { "type": "Info", "feature_id": "KNOWN_ENTITY", "description": "Known entity", "entity": "Lido" },
              { "type": "Warning", "feature_id": "NEW_ADDRESS", "description": "New address" }
            ]
          },
          "block": "21211118",
          "chain": "eip155:1"
        }
      }
    }
    """

    let features = try XCTUnwrap(decode(BlockaidScanEVMResponse.self, json).data?.rawResponse.validation?.features)

    XCTAssertEqual(features.count, 3)
    let objectEntity = try XCTUnwrap(features[0].entity?.value as? [String: Any])
    XCTAssertEqual(objectEntity["name"] as? String, "Uniswap")
    XCTAssertEqual(features[1].entity, AnyCodable("Lido"))
    XCTAssertNil(features[2].entity)
  }

  func test_blockaidScanEVMResponse_decodesSimulationWithNestedExposuresAndNewFields() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "simulation": {
            "status": "Success",
            "account_address": "0xabc",
            "block": 21211118,
            "chain": "ethereum",
            "transaction_action": "approve",
            "transaction_actions": ["approve"],
            "session_key": { "signer": "0xsigner", "permissions": [] },
            "cross_chain_asset_diffs": [{ "chain": "base", "diffs": [] }],
            "description": "Approves USDC for the spender",
            "assets_diffs": {
              "0xabc": [{
                "asset": { "type": "ERC20", "address": "0xusdc", "symbol": "USDC", "decimals": 6 },
                "in": [],
                "out": [{ "usd_price": "1.0", "summary": "Sent 1 USDC", "value": "1", "raw_value": "0xf4240" }]
              }]
            },
            "exposures": {
              "0xabc": [{
                "asset": { "type": "ERC20", "address": "0xusdc" },
                "spenders": { "0xspender": { "exposure": [{ "value": "1", "raw_value": "0xf4240" }], "approval": "0xffff", "is_approved_for_all": false } }
              }]
            },
            "total_usd_exposure": { "0xabc": { "0xspender": "1.0" } },
            "account_summary": {
              "exposures": [{ "asset": { "type": "ERC20" }, "spenders": { "0xspender": { "approval": "0xffff" } } }],
              "total_usd_exposure": { "0xspender": "1.0" }
            }
          },
          "block": "21211118",
          "chain": "eip155:1"
        }
      }
    }
    """

    let simulation = try XCTUnwrap(decode(BlockaidScanEVMResponse.self, json).data?.rawResponse.simulation)

    XCTAssertEqual(simulation.accountAddress, "0xabc")
    XCTAssertEqual(simulation.block, 21_211_118)
    XCTAssertEqual(simulation.chain, "ethereum")
    XCTAssertEqual(simulation.transactionAction, "approve")
    XCTAssertEqual(simulation.sessionKey?["signer"], AnyCodable("0xsigner"))
    XCTAssertEqual(simulation.crossChainAssetDiffs?.first?["chain"], AnyCodable("base"))
    XCTAssertNil(simulation.error)
    XCTAssertNil(simulation.errorDetails)
    XCTAssertEqual(simulation.description, "Approves USDC for the spender")
    let assetDiff = try XCTUnwrap(simulation.assetsDiffs?["0xabc"]?.first)
    XCTAssertNil(assetDiff.assetType)
    XCTAssertEqual(assetDiff.asset.symbol, "USDC")
    let exposure = try XCTUnwrap((simulation.exposures?["0xabc"]?.value as? [Any])?.first as? [String: Any])
    XCTAssertNotNil(exposure["spenders"] as? [String: Any])
    let totalUsdExposure = try XCTUnwrap(simulation.totalUsdExposure?["0xabc"]?.value as? [String: Any])
    XCTAssertEqual(totalUsdExposure["0xspender"] as? String, "1.0")
    XCTAssertNotNil(simulation.accountSummary?.exposures?.first?["spenders"]?.value as? [String: Any])
  }

  // MARK: Solana

  func test_blockaidScanSolanaResponse_decodesErroredScan() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "encoding": "base58",
          "status": "ERROR",
          "error": "Failed to simulate the transaction",
          "error_details": { "code": -32002, "message": "Blockhash not found", "type": "simulation_error" },
          "result": null,
          "policies": null,
          "request_id": "req-1"
        }
      }
    }
    """

    let rawResponse = try XCTUnwrap(decode(BlockaidScanSolanaResponse.self, json).data?.rawResponse)

    XCTAssertEqual(rawResponse.status, "ERROR")
    XCTAssertEqual(rawResponse.error, "Failed to simulate the transaction")
    XCTAssertEqual(rawResponse.errorDetails?["code"]?.value as? Int, -32002)
    XCTAssertEqual(rawResponse.errorDetails?["type"], AnyCodable("simulation_error"))
    XCTAssertNil(rawResponse.result)
    XCTAssertNil(rawResponse.policies)
    XCTAssertEqual(rawResponse.requestId, "req-1")
  }

  func test_blockaidScanSolanaResponse_decodesGasEstimationSlotAndNestedSimulation() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "encoding": "base58",
          "status": "SUCCESS",
          "policies": { "matched": [] },
          "result": {
            "validation": {
              "result_type": "Benign",
              "reason": "",
              "features": [],
              "description": "No issues found",
              "classification": "benign"
            },
            "simulation": {
              "status": "Success",
              "params": { "transactions": ["tx"], "chain": "mainnet" },
              "assets_diff": {
                "86xCnPeV": [{
                  "asset": { "type": "SOL", "name": "Solana", "symbol": "SOL", "decimals": 9 },
                  "in": null,
                  "out": { "usd_price": 1.5, "summary": "Sent 0.01 SOL", "value": 0.01, "raw_value": 10000000 }
                }]
              },
              "delegations": { "86xCnPeV": [{ "asset": { "type": "TOKEN", "address": "mint" }, "delegate": { "account_address": "dlg" } }] },
              "assets_ownership_diff": { "86xCnPeV": [{ "asset": { "type": "TOKEN" }, "pre_owner": "a", "post_owner": "b" }] },
              "account_summary": {
                "account_delegations": [{ "asset": { "type": "TOKEN" }, "delegation": { "amount": 1 } }],
                "account_ownerships_diff": [{ "asset": { "type": "TOKEN" }, "post_owner": "b" }],
                "total_usd_exposure": { "dlg": 12.5 }
              }
            },
            "gas_estimation": {
              "network_fee": "5000",
              "priority_fee": "1000",
              "account_rent_fees": [{ "account": "acc", "fee": 2039280 }],
              "total": "6000",
              "used": "150"
            },
            "slot": 312000000
          }
        }
      }
    }
    """

    let rawResponse = try XCTUnwrap(decode(BlockaidScanSolanaResponse.self, json).data?.rawResponse)
    let result = try XCTUnwrap(rawResponse.result)

    XCTAssertNotNil(rawResponse.policies?.value as? [String: Any])
    XCTAssertEqual(result.slot, 312_000_000)
    XCTAssertEqual(result.gasEstimation?.networkFee, "5000")
    XCTAssertEqual(result.gasEstimation?.priorityFee, "1000")
    XCTAssertEqual(result.gasEstimation?.accountRentFees?.first?["fee"]?.value as? Int, 2_039_280)
    XCTAssertEqual(result.gasEstimation?.total, "6000")
    XCTAssertEqual(result.gasEstimation?.used, "150")
    XCTAssertEqual(result.validation?.description, "No issues found")
    XCTAssertEqual(result.validation?.classification, "benign")
    let simulation = try XCTUnwrap(result.simulation)
    XCTAssertEqual(simulation.status, "Success")
    XCTAssertEqual(simulation.params?["chain"], AnyCodable("mainnet"))
    XCTAssertNil(simulation.assetsDiff?["86xCnPeV"]?.first?.assetType)
    XCTAssertNotNil(simulation.delegations?["86xCnPeV"]?.first?["delegate"]?.value as? [String: Any])
    XCTAssertEqual(simulation.assetsOwnershipDiff?["86xCnPeV"]?.first?["post_owner"], AnyCodable("b"))
    XCTAssertNotNil(simulation.accountSummary?.accountDelegations?.first?["delegation"]?.value as? [String: Any])
    XCTAssertEqual(simulation.accountSummary?.accountOwnershipsDiff?.first?["post_owner"], AnyCodable("b"))
    XCTAssertEqual(simulation.accountSummary?.totalUsdExposure?["dlg"]?.value as? Double, 12.5)
  }

  func test_blockaidScanSolanaResponse_decodesSimulationErrorWithNullSlot() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "status": "SUCCESS",
          "result": {
            "simulation": {
              "status": "Error",
              "error": "Insufficient funds for fee",
              "error_details": { "type": "insufficient_funds", "lamports": 5000 }
            },
            "slot": null
          }
        }
      }
    }
    """

    let result = try XCTUnwrap(decode(BlockaidScanSolanaResponse.self, json).data?.rawResponse.result)

    XCTAssertNil(result.slot)
    XCTAssertNil(result.gasEstimation)
    XCTAssertEqual(result.simulation?.status, "Error")
    XCTAssertEqual(result.simulation?.error, "Insufficient funds for fee")
    XCTAssertEqual(result.simulation?.errorDetails?["lamports"]?.value as? Int, 5000)
    XCTAssertNil(result.simulation?.accountSummary)
    XCTAssertNil(result.simulation?.assetsOwnershipDiff)
  }

  // MARK: Address

  func test_blockaidScanAddressRawResponse_decodesFeaturesAsObjectsOrStrings() throws {
    let objects = """
    {"result_type":"Malicious","features":[{"type":"Malicious","feature_id":"KNOWN_MALICIOUS","description":"Known malicious"}]}
    """
    let strings = """
    {"result_type":"Malicious","features":["KNOWN_MALICIOUS","DRAINER"]}
    """
    let absent = """
    {"result_type":"Benign","error":"Address not found"}
    """

    let fromObjects = try decode(BlockaidScanAddressRawResponse.self, objects)
    XCTAssertEqual(fromObjects.features?.first?.featureId, "KNOWN_MALICIOUS")
    XCTAssertNil(fromObjects.featureIds)
    try assertSameJSON(encoder.encode(fromObjects), objects)

    let fromStrings = try decode(BlockaidScanAddressRawResponse.self, strings)
    XCTAssertNil(fromStrings.features)
    XCTAssertEqual(fromStrings.featureIds, ["KNOWN_MALICIOUS", "DRAINER"])
    try assertSameJSON(encoder.encode(fromStrings), strings)

    let withoutFeatures = try decode(BlockaidScanAddressRawResponse.self, absent)
    XCTAssertNil(withoutFeatures.features)
    XCTAssertNil(withoutFeatures.featureIds)
    XCTAssertEqual(withoutFeatures.error, "Address not found")
    try assertSameJSON(encoder.encode(withoutFeatures), absent)
  }

  func test_blockaidScanAddressRawResponse_keepsTheResultWhenFeaturesHaveAnotherShape() throws {
    let decoded = try decode(BlockaidScanAddressRawResponse.self, #"{"result_type":"Warning","features":[1,2]}"#)

    XCTAssertEqual(decoded.resultType, "Warning")
    XCTAssertNil(decoded.features)
    XCTAssertNil(decoded.featureIds)
  }

  // MARK: Tokens

  func test_blockaidScanTokensResponse_decodesNewFields() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "results": {
            "0xtoken1": {
              "result_type": "Malicious",
              "malicious_score": "0.9",
              "attack_types": {
                "impersonator": { "score": "0.9", "threshold": "0.5", "features": { "impersonated": { "symbol": "USDC" }, "count": 2 } }
              },
              "chain": "ethereum",
              "address": "0xtoken1",
              "metadata": {
                "name": "USD Coin",
                "impersonation_targets": [{ "address": "0xusdc", "chain": "ethereum" }]
              },
              "financial_stats": {
                "trade_volume_24h_usd": 1250000.5,
                "markets": [{ "name": "uniswap-v3", "pair": "0xpair" }],
                "top_holders": [{ "address": "0xholder", "holding_percentage": 12.5, "label": "exchange", "name": "Binance" }]
              }
            }
          },
          "errors": { "0xbad": "Token not found" }
        }
      }
    }
    """

    let rawResponse = try XCTUnwrap(decode(BlockaidScanTokensResponse.self, json).data?.rawResponse)
    let result = try XCTUnwrap(rawResponse.results["0xtoken1"])

    XCTAssertEqual(rawResponse.errors?["0xbad"], AnyCodable("Token not found"))
    let attackFeatures = try XCTUnwrap(result.attackTypes?["impersonator"]?.features)
    XCTAssertNotNil(attackFeatures["impersonated"]?.value as? [String: Any])
    XCTAssertEqual(attackFeatures["count"]?.value as? Int, 2)
    XCTAssertEqual(result.metadata?.impersonationTargets?.first?["address"], AnyCodable("0xusdc"))
    XCTAssertEqual(result.financialStats?.tradeVolume24hUsd, 1_250_000.5)
    XCTAssertEqual(result.financialStats?.markets?.first?["name"], AnyCodable("uniswap-v3"))
    XCTAssertEqual(result.financialStats?.topHolders?.first?.label, "exchange")
    XCTAssertEqual(result.financialStats?.topHolders?.first?.name, "Binance")
  }

  // MARK: URL

  func test_blockaidScanURLResponse_decodesFractionalScoresAndModals() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "status": "hit",
          "url": "https://example.com",
          "malicious_score": 0.1,
          "is_reachable": true,
          "is_web3_site": true,
          "is_malicious": false,
          "attack_types": { "drainer": { "score": 0.85, "threshold": 0.5 } },
          "modals": [{ "type": "wallet_connect", "versions": ["v2"] }]
        }
      }
    }
    """

    let rawResponse = try XCTUnwrap(decode(BlockaidScanURLResponse.self, json).data?.rawResponse)

    XCTAssertEqual(rawResponse.maliciousScore, 0.1)
    XCTAssertEqual(rawResponse.attackTypes?["drainer"]?.score, 0.85)
    XCTAssertEqual(rawResponse.attackTypes?["drainer"]?.threshold, 0.5)
    XCTAssertEqual(rawResponse.modals?.first?.type, "wallet_connect")
    XCTAssertEqual(rawResponse.modals?.first?.versions, ["v2"])
  }

  // MARK: evaluateTransaction

  func test_blockaidValidateTrxRes_decodesAFailedSimulation() throws {
    let json = """
    {
      "chain": "ethereum",
      "simulation": {
        "status": "Error",
        "error": "execution reverted",
        "errorDetails": { "code": 3 },
        "description": "The transaction reverts"
      }
    }
    """

    let result = try decode(BlockaidValidateTrxRes.self, json)

    XCTAssertEqual(result.chain, "ethereum")
    XCTAssertNil(result.validation)
    XCTAssertNil(result.block)
    let simulation = try XCTUnwrap(result.simulation)
    XCTAssertEqual(simulation.status, "Error")
    XCTAssertEqual(simulation.error, "execution reverted")
    XCTAssertEqual(simulation.errorDetails?["code"]?.value as? Int, 3)
    XCTAssertEqual(simulation.description, "The transaction reverts")
    XCTAssertNil(simulation.assetsDiffs)
    XCTAssertNil(simulation.accountSummary)
    XCTAssertNil(simulation.addressDetails)
    XCTAssertNil(simulation.exposures)
    XCTAssertNil(simulation.totalUsdDiff)
    XCTAssertNil(simulation.totalUsdExposure)
  }

  func test_blockaidValidateTrxRes_decodesASuccessfulSimulationWithNewFields() throws {
    let json = """
    {
      "chain": "ethereum",
      "simulation": {
        "status": "Success",
        "accountAddress": "0xabc",
        "block": 21211118,
        "chain": "ethereum",
        "transactionAction": "native_transfer",
        "transactionActions": ["native_transfer"],
        "sessionKey": { "signer": "0xsigner" },
        "crossChainAssetDiffs": [{ "chain": "base" }],
        "accountSummary": { "assetsDiffs": [] },
        "addressDetails": {},
        "exposures": {},
        "totalUsdDiff": { "0xabc": { "in": "0", "out": "1", "total": "-1" } },
        "totalUsdExposure": {},
        "assetsDiffs": {
          "0xabc": [{
            "asset": { "type": "NATIVE", "symbol": "ETH" },
            "in": [],
            "out": [{ "value": "0.01" }],
            "assetType": "NATIVE",
            "balanceChanges": { "before": { "value": "1" }, "after": { "value": "0.99" } }
          }]
        }
      },
      "validation": {
        "status": "Success",
        "resultType": "Benign",
        "features": [{ "type": "Info", "featureId": "KNOWN_ADDRESS", "description": "Known address", "entity": { "name": "Exchange" } }]
      }
    }
    """

    let result = try decode(BlockaidValidateTrxRes.self, json)

    let simulation = try XCTUnwrap(result.simulation)
    XCTAssertEqual(simulation.accountAddress, "0xabc")
    XCTAssertEqual(simulation.block, 21_211_118)
    XCTAssertEqual(simulation.transactionAction, "native_transfer")
    XCTAssertEqual(simulation.transactionActions, ["native_transfer"])
    XCTAssertEqual(simulation.sessionKey?["signer"], AnyCodable("0xsigner"))
    XCTAssertEqual(simulation.crossChainAssetDiffs?.first?["chain"], AnyCodable("base"))
    let assetDiff = try XCTUnwrap(simulation.assetsDiffs?["0xabc"]?.first)
    XCTAssertEqual(assetDiff.assetType, "NATIVE")
    XCTAssertNotNil(assetDiff.balanceChanges?["before"]?.value as? [String: Any])
    XCTAssertEqual(assetDiff.out.first?["value"], AnyCodable("0.01"))
    let feature = try XCTUnwrap(result.validation?.features.first)
    XCTAssertEqual(feature.featureId, "KNOWN_ADDRESS")
    XCTAssertNotNil(feature.entity?.value as? [String: Any])
    XCTAssertNil(result.validation?.error)
  }

  func test_blockaidValidateTrxRes_decodesAnErrorValidation() throws {
    let json = """
    {
      "chain": "ethereum",
      "validation": {
        "status": "Success",
        "resultType": "Error",
        "features": [],
        "error": "Validation could not be completed"
      }
    }
    """

    let validation = try XCTUnwrap(decode(BlockaidValidateTrxRes.self, json).validation)

    XCTAssertEqual(validation.resultType, "Error")
    XCTAssertEqual(validation.error, "Validation could not be completed")
    XCTAssertTrue(validation.features.isEmpty)
  }
}

// MARK: - Staging captures (SDK-305)

/// Responses captured on 2026-12-21 from staging (`api.portalhq.dev`) through connect-api's
/// `/api/v3/clients/me/integrations/blockaid` proxy. Each is a whole response body, redacted:
/// lists are cut to their first two items, and the bodies hold only public addresses.
extension BlockaidCodableTests {
  /// `evm/scan`: a 0.01 ETH transfer, with validation and simulation. The request id in the asset
  /// logo URLs is a placeholder.
  static let capturedScanEVM = #"""
  {"data":{"rawResponse":{"validation":{"status":"Success","result_type":"Benign","classification":"","reason":"","description":"","features":[{"entity":"address","type":"Info","feature_id":"EIP7702_SMART_ACCOUNT","description":"The address is an eip7702 smart account.","address":"0xd8dA6BF26964aF9D7eEd9e03E53415D37aA96045"},{"entity":"address","type":"Benign","feature_id":"TRUSTED_ADDRESS","description":"A trusted address, safe to interact with","address":"0xd8dA6BF26964aF9D7eEd9e03E53415D37aA96045"}]},"simulation":{"status":"Success","assets_diffs":{"0x31C05D73F2333B5a176cFdBB7c5Ef96Ec7BB04AC":[{"asset_type":"NATIVE","asset":{"type":"NATIVE","chain_name":"Ethereum","decimals":18,"chain_id":1,"logo_url":"https://dm8wquhbuh2eq.cloudfront.net/chain/ethereum/sec/00000000-0000-4000-8000-000000000001","name":"Ether","symbol":"ETH"},"in":[{"usd_price":"14.788800000000001944","summary":"Receiving 0.01 ETH","value":"0.01","raw_value":"0x2386f26fc10000"}],"out":[],"balance_changes":{"before":{"usd_price":"0.17754862587752065","value":"0.000120056141051012","raw_value":"0x6d30bfa3f484"},"after":{"usd_price":"14.966348625877522594","value":"0.010120056141051012","raw_value":"0x23f4232f64f484"}}}],"0xd8dA6BF26964aF9D7eEd9e03E53415D37aA96045":[{"asset_type":"NATIVE","asset":{"type":"NATIVE","chain_name":"Ethereum","decimals":18,"chain_id":1,"logo_url":"https://dm8wquhbuh2eq.cloudfront.net/chain/ethereum/sec/00000000-0000-4000-8000-000000000001","name":"Ether","symbol":"ETH"},"in":[],"out":[{"usd_price":"14.788800000000001944","summary":"Sending 0.01 ETH","value":"0.01","raw_value":"0x2386f26fc10000"}],"balance_changes":{"before":{"usd_price":"8861.651127552626373569","value":"5.992136703148751131","raw_value":"0x5328589574c2f977"},"after":{"usd_price":"8846.862327552626371624","value":"5.982136703148751344","raw_value":"0x5304d1a30501f977"}}}]},"transaction_actions":["native_transfer"],"params":{"from":"0xd8dA6BF26964aF9D7eEd9e03E53415D37aA96045","to":"0x31C05D73F2333B5a176cFdBB7c5Ef96Ec7BB04AC","value":"0x2386f26fc10000","data":"0x","block_tag":"latest","chain":"ethereum"},"total_usd_diff":{"0xd8dA6BF26964aF9D7eEd9e03E53415D37aA96045":{"in":"0.0","out":"14.788800000000001944","total":"-14.788800000000001944"},"0x31C05D73F2333B5a176cFdBB7c5Ef96Ec7BB04AC":{"in":"14.788800000000001944","out":"0.0","total":"14.788800000000001944"}},"exposures":{},"total_usd_exposure":{},"address_details":{"0xd8dA6BF26964aF9D7eEd9e03E53415D37aA96045":{"name_tag":"Authority","is_eoa":false},"0x31C05D73F2333B5a176cFdBB7c5Ef96Ec7BB04AC":{"is_eoa":true}},"account_summary":{"assets_diffs":[{"asset_type":"NATIVE","asset":{"type":"NATIVE","chain_name":"Ethereum","decimals":18,"chain_id":1,"logo_url":"https://dm8wquhbuh2eq.cloudfront.net/chain/ethereum/sec/00000000-0000-4000-8000-000000000001","name":"Ether","symbol":"ETH"},"in":[],"out":[{"usd_price":"14.788800000000001944","summary":"Sending 0.01 ETH","value":"0.01","raw_value":"0x2386f26fc10000"}],"balance_changes":{"before":{"usd_price":"8861.651127552626373569","value":"5.992136703148751131","raw_value":"0x5328589574c2f977"},"after":{"usd_price":"8846.862327552626371624","value":"5.982136703148751344","raw_value":"0x5304d1a30501f977"}}}],"traces":[{"type":"NativeAssetTrace","trace_type":"AssetTrace","from_address":"0xd8dA6BF26964aF9D7eEd9e03E53415D37aA96045","to_address":"0x31C05D73F2333B5a176cFdBB7c5Ef96Ec7BB04AC","asset":{"type":"NATIVE","chain_name":"Ethereum","decimals":18,"chain_id":1,"logo_url":"https://dm8wquhbuh2eq.cloudfront.net/chain/ethereum/sec/00000000-0000-4000-8000-000000000001","name":"Ether","symbol":"ETH"},"diff":{"usd_price":"14.788800000000001944","value":"0.01","raw_value":"0x2386f26fc10000"}}],"total_usd_diff":{"in":"0.0","out":"14.788800000000001944","total":"-14.788800000000001944"},"exposures":[],"total_usd_exposure":{}}},"block":"26680560","chain":"eip155:1","account_address":"0xd8dA6BF26964aF9D7eEd9e03E53415D37aA96045"}}}
  """#

  /// `solana/scan`: the SPM Example's 2 SOL transfer, which Blockaid flags as malicious. The request
  /// id, which also appears in the asset logo URLs, is a placeholder.
  static let capturedScanSolana = #"""
  {"data":{"rawResponse":{"encoding":"base58","status":"SUCCESS","result":{"simulation":{"assets_diff":{"86xCnPeV69n6t3DnyGvkKobf9FdN2H9oiVDdaMpo2MMY":[{"asset":{"type":"SOL","name":"SOL","symbol":"SOL","decimals":9,"logo":"https://dm8wquhbuh2eq.cloudfront.net/chain/solana-mainnet/sec/00000000-0000-4000-8000-000000000001"},"in":null,"out":{"usd_price":114.58,"summary":"Lost approximately 114.58$","value":2,"raw_value":2000000000},"asset_type":"SOL"}],"woN4W93ijGmYd9vdz1XujN4MkNvnhD1sXrvtRv3KHgD":[{"asset":{"type":"SOL","name":"SOL","symbol":"SOL","decimals":9,"logo":"https://dm8wquhbuh2eq.cloudfront.net/chain/solana-mainnet/sec/00000000-0000-4000-8000-000000000001"},"in":{"usd_price":114.58,"summary":"Gained approximately 114.58$","value":2,"raw_value":2000000000},"out":null,"asset_type":"SOL"}]},"delegations":{},"assets_ownership_diff":{},"accounts_details":[{"account_address":"11111111111111111111111111111111","description":"System Program","type":"NATIVE_PROGRAM","was_written_to":false,"was_created":false},{"account_address":"86xCnPeV69n6t3DnyGvkKobf9FdN2H9oiVDdaMpo2MMY","description":null,"type":"SYSTEM_ACCOUNT","was_written_to":true,"was_created":false}],"account_summary":{"account_assets_diff":[{"asset":{"type":"SOL","name":"SOL","symbol":"SOL","decimals":9,"logo":"https://dm8wquhbuh2eq.cloudfront.net/chain/solana-mainnet/sec/00000000-0000-4000-8000-000000000001"},"in":null,"out":{"usd_price":114.58,"summary":"Lost approximately 114.58$","value":2,"raw_value":2000000000},"asset_type":"SOL"}],"account_delegations":[],"account_ownerships_diff":[],"total_usd_diff":{"in":0,"out":114.58,"total":-114.58},"total_usd_exposure":{}},"transaction_actions":["native_transfer"],"params":{"from":"86xCnPeV69n6t3DnyGvkKobf9FdN2H9oiVDdaMpo2MMY","to":"11111111111111111111111111111111","value":"2","data":null,"block_tag":"484308033","chain":"mainnet","calldata":{"function_selector":"transfer","function_signature":"transfer(source:address, destination:address, lamports:int)","function_declaration":"transfer(source:address, destination:address, lamports:int)","params":[{"type":"address","value":"86xCnPeV69n6t3DnyGvkKobf9FdN2H9oiVDdaMpo2MMY","internalType":null,"name":"source"},{"type":"address","value":"woN4W93ijGmYd9vdz1XujN4MkNvnhD1sXrvtRv3KHgD","internalType":null,"name":"destination"}]},"memo":null}},"validation":{"result_type":"Malicious","reason":"transfer_farming","classification":"known_malicious","description":"The transaction transfers tokens to a known malicious address","features":["Account woN4W93ijGmYd9vdz1XujN4MkNvnhD1sXrvtRv3KHgD is known for being malicious"],"extended_features":[{"type":"Malicious","feature_id":"KNOWN_MALICIOUS_ADDRESS","description":"This address has recorded malicious activity","address":"woN4W93ijGmYd9vdz1XujN4MkNvnhD1sXrvtRv3KHgD"}]},"gas_estimation":null,"slot":484308033},"error":null,"error_details":null,"request_id":"00000000-0000-4000-8000-000000000001","policies":null}}}
  """#

  /// `url/scan` for `https://uniswap.org`.
  static let capturedScanURL = #"""
  {"data":{"rawResponse":{"status":"hit","url":"https://uniswap.org","scan_start_time":"2026-12-21T18:18:39.848000","scan_end_time":"2026-12-21T18:22:58.001000","malicious_score":0,"is_reachable":true,"is_web3_site":true,"is_malicious":false,"attack_types":{},"network_operations":["","cloudflare.com"],"json_rpc_operations":["eth_accounts","eth_chainId"],"contract_write":{"contract_addresses":[],"functions":{}},"contract_read":{"contract_addresses":[],"functions":{}},"modals":[{"type":"Privy","versions":["react-auth:3.17.0"]}]}}}
  """#

  /// `address/scan` for USDC on Ethereum.
  static let capturedScanAddressEVM = #"""
  {"data":{"rawResponse":{"result_type":"Benign","features":[{"type":"Benign","feature_id":"TRUSTED_CONTRACT","description":"A trusted contract, safe to interact with"},{"type":"Benign","feature_id":"VERIFIED_CONTRACT","description":"This contract is verified"}],"label":"Circle: USDC Token"}}}
  """#

  /// `address/scan` for wrapped SOL on Solana.
  static let capturedScanAddressSolana = #"""
  {"data":{"rawResponse":{"result_type":"Benign","features":[]}}}
  """#

  /// `tokens/scan` for WETH and USDC on Ethereum.
  static let capturedScanTokens = #"""
  {"data":{"rawResponse":{"results":{"0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2":{"result_type":"Benign","malicious_score":"0.0","attack_types":{},"chain":"eip155:1","address":"0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2","metadata":{"type":"Fungible","name":"Wrapped Ether","symbol":"WETH","decimals":18,"image_url":"https://dm8wquhbuh2eq.cloudfront.net/token/0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2/ethereum","description":null,"deployer":"0x4f26ffbe5f04ed43630fdc30a87638d53d0b0876","deployer_balance":{"amount":0.0042501181000001,"amount_wei":"4250118100000100"},"contract_balance":{"amount":767.1007833305217,"amount_wei":"767100783330521695752"},"owner_balance":{"amount":null,"amount_wei":null},"owner":null,"creation_timestamp":"2017-12-12T11:17:35","external_links":{"homepage":"https://ethereum.org/en/wrapped-eth","twitter_page":null,"telegram_channel_id":null},"urls":[],"malicious_urls":[],"token_creation_initiator":"0x4f26ffbe5f04ed43630fdc30a87638d53d0b0876","impersonation_targets":[]},"fees":{"transfer":0,"transfer_fee_max_amount":null,"buy":0,"sell":0},"features":[{"feature_id":"SIGNIFICANT_USD_RESERVES","type":"Benign","description":"The token has a large amount of USD reserves in liquidity pools."},{"feature_id":"HIGH_TRADE_VOLUME","type":"Benign","description":"Token with high trade volume in last 24 hours"}],"trading_limits":{"max_buy":{"amount":null,"amount_wei":null},"max_sell":{"amount":null,"amount_wei":null},"max_holding":{"amount":null,"amount_wei":null},"sell_limit_per_block":null},"financial_stats":{"supply":2.1744081626427032e+24,"holders_count":3641825,"usd_price_per_unit":1477.9,"trade_volume_24h_usd":204793067,"burned_liquidity_percentage":0,"locked_liquidity_percentage":0,"top_holders":[{"label":"contract","name":"Aave:  Ethereum WETH V3","address":"0x4d5f47fa6a74757f35c14fd3a6ef8e3c9bc514e8","holding_percentage":18.388},{"label":"contract","name":"Sky: Gem Join","address":"0xf04a5cc80b1e94c69b48f5ee68a08cd2f09a7c3e","holding_percentage":13.506}],"total_reserve_in_usd":663365303.781894,"dev_holding_percentage":1.9546091543524414e-07,"snipers_holding_percentage":null,"initial_snipers_holding_percentage":null,"bundlers_holding_percentage":null,"insiders_holding_percentage":null,"snipers":null,"markets":[{"market_type":"AMM","market_name":"uniswap_v3","pair_name":"USDC / WETH","address":"0x8ad599c3a0ff1de082011efddc58f1908eb6e6d8","base_token":"0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48","quote_token":"0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2","reserve_in_usd":69802526.4911},{"market_type":"AMM","market_name":"uniswap_v3","pair_name":"WETH / USDC","address":"0x88e6a0c2ddd26feeb64f039a2c41296fcb3f5640","base_token":"0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48","quote_token":"0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2","reserve_in_usd":55125475.123}]}},"0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48":{"result_type":"Benign","malicious_score":"0.0","attack_types":{},"chain":"eip155:1","address":"0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48","metadata":{"type":"Fungible","name":"USD Coin","symbol":"USDC","decimals":6,"image_url":"https://dm8wquhbuh2eq.cloudfront.net/token/0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48/ethereum","description":null,"deployer":"0x95ba4cf87d6723ad9c0db21737d862be80e93911","deployer_balance":{"amount":2505.454092,"amount_wei":"2505454092"},"contract_balance":{"amount":0,"amount_wei":"0"},"owner_balance":{"amount":0.018345,"amount_wei":"18345"},"owner":"0xfcb19e6a322b27c06842a71e8c725399f049ae3a","creation_timestamp":"2018-08-03T19:28:24","external_links":{"homepage":"https://www.circle.com/en/usdc","twitter_page":"circle","telegram_channel_id":null},"urls":[],"malicious_urls":[],"token_creation_initiator":"0x95ba4cf87d6723ad9c0db21737d862be80e93911","impersonation_targets":[]},"fees":{"transfer":0,"transfer_fee_max_amount":null,"buy":0,"sell":0},"features":[{"feature_id":"SIGNIFICANT_USD_RESERVES","type":"Benign","description":"The token has a large amount of USD reserves in liquidity pools."},{"feature_id":"HIGH_TRADE_VOLUME","type":"Benign","description":"Token with high trade volume in last 24 hours"}],"trading_limits":{"max_buy":null,"max_sell":null,"max_holding":null,"sell_limit_per_block":null},"financial_stats":{"supply":46578186598234424,"holders_count":9291601,"usd_price_per_unit":0.99753,"trade_volume_24h_usd":367518739,"burned_liquidity_percentage":0,"locked_liquidity_percentage":0,"top_holders":[{"label":"wallet","name":"Sky: PSM","address":"0x37305b1cd40574e4c5ce33f8e8306be057fd7341","holding_percentage":9.074},{"label":"contract","name":"Binance 91","address":"0xe1940f578743367f38d3f25c2d2d32d6636929b6","holding_percentage":3.65}],"total_reserve_in_usd":332680467.9845475,"dev_holding_percentage":5.379028843718382e-06,"snipers_holding_percentage":null,"initial_snipers_holding_percentage":null,"bundlers_holding_percentage":null,"insiders_holding_percentage":null,"snipers":null,"markets":[{"market_type":"UNKNOWN","market_name":"curve","pair_name":"DAI / USDC","address":"0xbebc44782c7db0a1a60cb6fe97d0b483032ff1c7","base_token":"0x6b175474e89094c44da98b954eedeac495271d0f","quote_token":"0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48","reserve_in_usd":161702045.82},{"market_type":"AMM","market_name":"uniswap_v3","pair_name":"USDC / WETH","address":"0x8ad599c3a0ff1de082011efddc58f1908eb6e6d8","base_token":"0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2","quote_token":"0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48","reserve_in_usd":70076857.3937}]}}},"errors":{}}}}
  """#

  func test_capturedScanEVM_decodes() throws {
    let raw = try XCTUnwrap(decode(BlockaidScanEVMResponse.self, Self.capturedScanEVM).data?.rawResponse)

    XCTAssertEqual(raw.block, "26680560")
    XCTAssertEqual(raw.chain, "eip155:1")
    XCTAssertEqual(raw.accountAddress, "0xd8dA6BF26964aF9D7eEd9e03E53415D37aA96045")
    let feature = try XCTUnwrap(raw.validation?.features?.first)
    XCTAssertEqual(feature.featureId, "EIP7702_SMART_ACCOUNT")
    XCTAssertEqual(feature.entity, AnyCodable("address"))
    let simulation = try XCTUnwrap(raw.simulation)
    XCTAssertEqual(simulation.status, "Success")
    XCTAssertEqual(simulation.transactionActions, ["native_transfer"])
    let assetDiff = try XCTUnwrap(simulation.assetsDiffs?["0x31C05D73F2333B5a176cFdBB7c5Ef96Ec7BB04AC"]?.first)
    XCTAssertEqual(assetDiff.assetType, "NATIVE")
    XCTAssertNotNil(assetDiff.balanceChanges)
    XCTAssertEqual(simulation.exposures?.isEmpty, true)
    XCTAssertEqual(simulation.totalUsdExposure?.isEmpty, true)
    XCTAssertEqual(simulation.accountSummary?.exposures?.isEmpty, true)
    // Blockaid sends the account address, block and chain on the scan root, not on the simulation.
    XCTAssertNil(simulation.accountAddress)
    XCTAssertNil(simulation.block)
    XCTAssertNil(simulation.chain)
    XCTAssertNil(simulation.error)
  }

  func test_capturedScanSolana_decodes() throws {
    let raw = try XCTUnwrap(decode(BlockaidScanSolanaResponse.self, Self.capturedScanSolana).data?.rawResponse)

    XCTAssertEqual(raw.status, "SUCCESS")
    XCTAssertEqual(raw.requestId, "00000000-0000-4000-8000-000000000001")
    XCTAssertNil(raw.policies)
    XCTAssertNil(raw.errorDetails)
    let result = try XCTUnwrap(raw.result)
    XCTAssertEqual(result.slot, 484_308_033)
    XCTAssertNil(result.gasEstimation)
    let validation = try XCTUnwrap(result.validation)
    XCTAssertEqual(validation.resultType, "Malicious")
    XCTAssertEqual(validation.classification, "known_malicious")
    XCTAssertEqual(validation.description, "The transaction transfers tokens to a known malicious address")
    XCTAssertEqual(validation.extendedFeatures?.first?.featureId, "KNOWN_MALICIOUS_ADDRESS")
    let simulation = try XCTUnwrap(result.simulation)
    XCTAssertEqual(simulation.assetsDiff?["86xCnPeV69n6t3DnyGvkKobf9FdN2H9oiVDdaMpo2MMY"]?.first?.assetType, "SOL")
    XCTAssertEqual(simulation.params?["chain"], AnyCodable("mainnet"))
    XCTAssertNotNil(simulation.params?["calldata"]?.value as? [String: Any])
    XCTAssertEqual(simulation.delegations?.isEmpty, true)
    XCTAssertEqual(simulation.accountSummary?.totalUsdExposure?.isEmpty, true)
    XCTAssertNil(simulation.error)
  }

  func test_capturedScanURL_decodes() throws {
    let raw = try XCTUnwrap(decode(BlockaidScanURLResponse.self, Self.capturedScanURL).data?.rawResponse)

    XCTAssertEqual(raw.status, "hit")
    XCTAssertEqual(raw.maliciousScore, 0)
    XCTAssertEqual(raw.attackTypes?.isEmpty, true)
    XCTAssertEqual(raw.modals?.count, 1)
    XCTAssertEqual(raw.modals?.first?.type, "Privy")
    XCTAssertEqual(raw.modals?.first?.versions, ["react-auth:3.17.0"])
  }

  func test_capturedScanAddress_decodesFeatureObjectsAndAnEmptyList() throws {
    let evm = try XCTUnwrap(decode(BlockaidScanAddressResponse.self, Self.capturedScanAddressEVM).data?.rawResponse)
    let solana = try XCTUnwrap(decode(BlockaidScanAddressResponse.self, Self.capturedScanAddressSolana).data?.rawResponse)

    XCTAssertEqual(evm.resultType, "Benign")
    XCTAssertEqual(evm.features?.map(\.featureId), ["TRUSTED_CONTRACT", "VERIFIED_CONTRACT"])
    XCTAssertNil(evm.featureIds)
    XCTAssertEqual(solana.resultType, "Benign")
    XCTAssertEqual(solana.features?.isEmpty, true)
    XCTAssertNil(solana.featureIds)
  }

  func test_capturedScanTokens_decodes() throws {
    let raw = try XCTUnwrap(decode(BlockaidScanTokensResponse.self, Self.capturedScanTokens).data?.rawResponse)

    XCTAssertEqual(raw.results.count, 2)
    XCTAssertEqual(raw.errors?.isEmpty, true)
    let usdc = try XCTUnwrap(raw.results["0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48"])
    XCTAssertEqual(usdc.resultType, "Benign")
    XCTAssertEqual(usdc.metadata?.impersonationTargets?.isEmpty, true)
    let stats = try XCTUnwrap(usdc.financialStats)
    XCTAssertEqual(stats.tradeVolume24hUsd, 367_518_739)
    XCTAssertEqual(stats.markets?.count, 2)
    XCTAssertNotNil(stats.markets?.first?["pair_name"]?.value as? String)
    XCTAssertEqual(stats.topHolders?.first?.label, "wallet")
    XCTAssertEqual(stats.topHolders?.first?.name, "Sky: PSM")
  }
}
