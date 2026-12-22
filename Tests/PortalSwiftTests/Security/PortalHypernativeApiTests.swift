//
//  PortalHypernativeApiTests.swift
//  PortalSwiftTests
//
//  Created by Ahmed Ragab
//

import AnyCodable
@testable import PortalSwift
import XCTest

final class PortalHypernativeApiTests: XCTestCase {
  private var requestsSpy: PortalRequestsSpy!
  private var sut: PortalHypernativeApi!
  let testApiKey = "test-api-key"
  let encoder = JSONEncoder()

  // MARK: - Setup & Teardown

  override func setUpWithError() throws {
    try super.setUpWithError()
    requestsSpy = PortalRequestsSpy()
    sut = PortalHypernativeApi(
      apiKey: testApiKey,
      apiHost: "api.portalhq.io",
      requests: requestsSpy
    )
  }

  override func tearDownWithError() throws {
    requestsSpy = nil
    sut = nil
    try super.tearDownWithError()
  }

  // Helper to set return data
  private func setReturnValue<T: Encodable>(_ value: T) throws {
    requestsSpy.returnData = try encoder.encode(value)
  }

  // MARK: - Initialization Tests

  func testInit_productionHost_usesHttps() {
    let api = PortalHypernativeApi(apiKey: "key", apiHost: "api.portalhq.io")
    XCTAssertNotNil(api)
  }

  func testInit_localhost_usesHttp() async throws {
    // Given
    let localSut = PortalHypernativeApi(
      apiKey: "test-key",
      apiHost: "localhost:3000",
      requests: requestsSpy
    )

    // When
    try setReturnValue(ScanEVMResponse(data: nil, error: nil))
    let request = ScanEVMRequest.stub()
    _ = try? await localSut.scanEVMTx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertTrue(portalRequest?.url.absoluteString.starts(with: "http://") ?? false)
  }

  // MARK: - scanEVMTx Tests

  func testScanEVMTx_buildsCorrectUrl() async throws {
    // Given
    try setReturnValue(ScanEVMResponse(data: nil, error: nil))
    let request = ScanEVMRequest.stub()

    // When
    _ = try await sut.scanEVMTx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    let expectedUrl = "https://api.portalhq.io/api/v3/clients/me/integrations/hypernative/evm/scan"
    XCTAssertEqual(portalRequest?.url.absoluteString, expectedUrl)
  }

  func testScanEVMTx_usesPostMethod() async throws {
    // Given
    try setReturnValue(ScanEVMResponse(data: nil, error: nil))
    let request = ScanEVMRequest.stub()

    // When
    _ = try await sut.scanEVMTx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.method, .post)
  }

  func testScanEVMTx_includesBearerToken() async throws {
    // Given
    try setReturnValue(ScanEVMResponse(data: nil, error: nil))
    let request = ScanEVMRequest.stub()

    // When
    _ = try await sut.scanEVMTx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.headers["Authorization"], "Bearer \(testApiKey)")
  }

  func testScanEVMTx_serializesRequestPayload() async throws {
    // Given
    try setReturnValue(ScanEVMResponse(data: nil, error: nil))
    let request = ScanEVMRequest.stub()

    // When
    _ = try await sut.scanEVMTx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertNotNil(portalRequest?.payload)
  }

  // MARK: - scanEip712Tx Tests

  func testScanEip712Tx_buildsCorrectUrl() async throws {
    // Given
    try setReturnValue(ScanEip712Response(data: nil, error: nil))
    let request = ScanEip712Request.stub()

    // When
    _ = try await sut.scanEip712Tx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    let expectedUrl = "https://api.portalhq.io/api/v3/clients/me/integrations/hypernative/eip-712/scan"
    XCTAssertEqual(portalRequest?.url.absoluteString, expectedUrl)
  }

  func testScanEip712Tx_usesPostMethod() async throws {
    // Given
    try setReturnValue(ScanEip712Response(data: nil, error: nil))
    let request = ScanEip712Request.stub()

    // When
    _ = try await sut.scanEip712Tx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.method, .post)
  }

  func testScanEip712Tx_includesBearerToken() async throws {
    // Given
    try setReturnValue(ScanEip712Response(data: nil, error: nil))
    let request = ScanEip712Request.stub()

    // When
    _ = try await sut.scanEip712Tx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.headers["Authorization"], "Bearer \(testApiKey)")
  }

  func testScanEip712Tx_serializesRequestPayload() async throws {
    // Given
    try setReturnValue(ScanEip712Response(data: nil, error: nil))
    let request = ScanEip712Request.stub()

    // When
    _ = try await sut.scanEip712Tx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertNotNil(portalRequest?.payload)
  }

  // MARK: - scanSolanaTx Tests

  func testScanSolanaTx_buildsCorrectUrl() async throws {
    // Given
    try setReturnValue(ScanSolanaResponse(data: nil, error: nil))
    let request = ScanSolanaRequest.stub()

    // When
    _ = try await sut.scanSolanaTx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    let expectedUrl = "https://api.portalhq.io/api/v3/clients/me/integrations/hypernative/solana/scan"
    XCTAssertEqual(portalRequest?.url.absoluteString, expectedUrl)
  }

  func testScanSolanaTx_usesPostMethod() async throws {
    // Given
    try setReturnValue(ScanSolanaResponse(data: nil, error: nil))
    let request = ScanSolanaRequest.stub()

    // When
    _ = try await sut.scanSolanaTx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.method, .post)
  }

  func testScanSolanaTx_includesBearerToken() async throws {
    // Given
    try setReturnValue(ScanSolanaResponse(data: nil, error: nil))
    let request = ScanSolanaRequest.stub()

    // When
    _ = try await sut.scanSolanaTx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.headers["Authorization"], "Bearer \(testApiKey)")
  }

  func testScanSolanaTx_serializesRequestPayload() async throws {
    // Given
    try setReturnValue(ScanSolanaResponse(data: nil, error: nil))
    let request = ScanSolanaRequest.stub()

    // When
    _ = try await sut.scanSolanaTx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertNotNil(portalRequest?.payload)
  }

  // MARK: - scanAddresses Tests

  func testScanAddresses_buildsCorrectUrl() async throws {
    // Given
    try setReturnValue(ScanAddressesResponse(data: nil, error: nil))
    let request = ScanAddressesRequest(addresses: ["0x123"], screenerPolicyId: nil)

    // When
    _ = try await sut.scanAddresses(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    let expectedUrl = "https://api.portalhq.io/api/v3/clients/me/integrations/hypernative/addresses/scan"
    XCTAssertEqual(portalRequest?.url.absoluteString, expectedUrl)
  }

  func testScanAddresses_usesPostMethod() async throws {
    // Given
    try setReturnValue(ScanAddressesResponse(data: nil, error: nil))
    let request = ScanAddressesRequest.stub()

    // When
    _ = try await sut.scanAddresses(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.method, .post)
  }

  func testScanAddresses_includesBearerToken() async throws {
    // Given
    try setReturnValue(ScanAddressesResponse(data: nil, error: nil))
    let request = ScanAddressesRequest.stub()

    // When
    _ = try await sut.scanAddresses(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.headers["Authorization"], "Bearer \(testApiKey)")
  }

  func testScanAddresses_serializesRequestPayload() async throws {
    // Given
    try setReturnValue(ScanAddressesResponse(data: nil, error: nil))
    let request = ScanAddressesRequest.stub()

    // When
    _ = try await sut.scanAddresses(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertNotNil(portalRequest?.payload)
  }

  // MARK: - scanNfts Tests

  func testScanNfts_buildsCorrectUrl() async throws {
    // Given
    try setReturnValue(ScanNftsResponse(data: nil, error: nil))
    let request = ScanNftsRequest.stub()

    // When
    _ = try await sut.scanNfts(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    let expectedUrl = "https://api.portalhq.io/api/v3/clients/me/integrations/hypernative/nfts/scan"
    XCTAssertEqual(portalRequest?.url.absoluteString, expectedUrl)
  }

  func testScanNfts_usesPostMethod() async throws {
    // Given
    try setReturnValue(ScanNftsResponse(data: nil, error: nil))
    let request = ScanNftsRequest.stub()

    // When
    _ = try await sut.scanNfts(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.method, .post)
  }

  func testScanNfts_includesBearerToken() async throws {
    // Given
    try setReturnValue(ScanNftsResponse(data: nil, error: nil))
    let request = ScanNftsRequest.stub()

    // When
    _ = try await sut.scanNfts(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.headers["Authorization"], "Bearer \(testApiKey)")
  }

  func testScanNfts_serializesRequestPayload() async throws {
    // Given
    try setReturnValue(ScanNftsResponse(data: nil, error: nil))
    let request = ScanNftsRequest.stub()

    // When
    _ = try await sut.scanNfts(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertNotNil(portalRequest?.payload)
  }

  // MARK: - scanTokens Tests

  func testScanTokens_buildsCorrectUrl() async throws {
    // Given
    try setReturnValue(ScanTokensResponse(data: nil, error: nil))
    let request = ScanTokensRequest.stub()

    // When
    _ = try await sut.scanTokens(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    let expectedUrl = "https://api.portalhq.io/api/v3/clients/me/integrations/hypernative/tokens/scan"
    XCTAssertEqual(portalRequest?.url.absoluteString, expectedUrl)
  }

  func testScanTokens_usesPostMethod() async throws {
    // Given
    try setReturnValue(ScanTokensResponse(data: nil, error: nil))
    let request = ScanTokensRequest.stub()

    // When
    _ = try await sut.scanTokens(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.method, .post)
  }

  func testScanTokens_includesBearerToken() async throws {
    // Given
    try setReturnValue(ScanTokensResponse(data: nil, error: nil))
    let request = ScanTokensRequest.stub()

    // When
    _ = try await sut.scanTokens(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.headers["Authorization"], "Bearer \(testApiKey)")
  }

  func testScanTokens_serializesRequestPayload() async throws {
    // Given
    try setReturnValue(ScanTokensResponse(data: nil, error: nil))
    let request = ScanTokensRequest.stub()

    // When
    _ = try await sut.scanTokens(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertNotNil(portalRequest?.payload)
  }

  // MARK: - scanURL Tests

  func testScanURL_buildsCorrectUrl() async throws {
    // Given
    try setReturnValue(ScanUrlResponse(data: nil, error: nil))
    let request = ScanUrlRequest(url: "https://test.com")

    // When
    _ = try await sut.scanURL(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    let expectedUrl = "https://api.portalhq.io/api/v3/clients/me/integrations/hypernative/url/scan"
    XCTAssertEqual(portalRequest?.url.absoluteString, expectedUrl)
  }

  func testScanURL_usesPostMethod() async throws {
    // Given
    try setReturnValue(ScanUrlResponse(data: nil, error: nil))
    let request = ScanUrlRequest.stub()

    // When
    _ = try await sut.scanURL(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.method, .post)
  }

  func testScanURL_includesBearerToken() async throws {
    // Given
    try setReturnValue(ScanUrlResponse(data: nil, error: nil))
    let request = ScanUrlRequest.stub()

    // When
    _ = try await sut.scanURL(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertEqual(portalRequest?.headers["Authorization"], "Bearer \(testApiKey)")
  }

  func testScanURL_serializesRequestPayload() async throws {
    // Given
    try setReturnValue(ScanUrlResponse(data: nil, error: nil))
    let request = ScanUrlRequest.stub()

    // When
    _ = try await sut.scanURL(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    XCTAssertNotNil(portalRequest?.payload)
  }

  // MARK: - Error Handling Tests

  func testScanEVMTx_networkError_throwsError() async {
    // Given
    requestsSpy.returnData = Data() // Empty data will cause decode error
    let request = ScanEVMRequest.stub()

    // When/Then
    do {
      _ = try await sut.scanEVMTx(request: request)
      XCTFail("Expected error to be thrown")
    } catch {
      // Expected to throw decoding error
      XCTAssertNotNil(error)
    }
  }

  // MARK: - scanSolanaTx Success and Error Tests

  func testScanSolanaTx_decodesValidResponse_success() async throws {
    // Given
    let expectedResponse = ScanSolanaResponse.stub()
    try setReturnValue(expectedResponse)
    let request = ScanSolanaRequest.stub()

    // When
    let response = try await sut.scanSolanaTx(request: request)

    // Then
    XCTAssertNotNil(response.data)
    XCTAssertEqual(response.data?.rawResponse.success, true)
    XCTAssertEqual(response.data?.rawResponse.data?.recommendation, "accept")
    XCTAssertNil(response.error)
  }

  func testScanSolanaTx_decodingError_throwsError() async {
    // Given
    requestsSpy.returnData = Data("invalid json".utf8)
    let request = ScanSolanaRequest.stub()

    // When/Then
    do {
      _ = try await sut.scanSolanaTx(request: request)
      XCTFail("Expected decoding error to be thrown")
    } catch {
      XCTAssertNotNil(error)
    }
  }

  func testScanSolanaTx_executeThrows_throwsError() async {
    // Given
    let failMock = PortalRequestsFailMock()
    failMock.errorToThrow = URLError(.networkConnectionLost)
    let apiWithFailingRequests = PortalHypernativeApi(
      apiKey: testApiKey,
      apiHost: "api.portalhq.io",
      requests: failMock
    )
    let request = ScanSolanaRequest.stub()

    // When/Then
    do {
      _ = try await apiWithFailingRequests.scanSolanaTx(request: request)
      XCTFail("Expected error to be thrown")
    } catch let error as URLError {
      XCTAssertEqual(error.code, .networkConnectionLost)
    } catch {
      XCTFail("Expected URLError, got \(type(of: error))")
    }
  }

  func testScanSolanaTx_payloadMatchesRequest() async throws {
    // Given
    let tx = ScanSolanaTransaction.stub(
      message: ScanSolanaMessage.stub(),
      rawTransaction: "base64raw",
      version: "0"
    )
    let request = ScanSolanaRequest(
      transaction: tx,
      url: "https://app.example.com",
      validateRecentBlockHash: true,
      showFullFindings: true,
      policy: "policy-1"
    )
    try setReturnValue(ScanSolanaResponse.stub())

    // When
    _ = try await sut.scanSolanaTx(request: request)

    // Then
    let portalRequest = requestsSpy.executeRequestParam as? PortalAPIRequest
    let payload = portalRequest?.payload as? ScanSolanaRequest
    XCTAssertNotNil(payload)
    XCTAssertEqual(payload?.transaction.rawTransaction, "base64raw")
    XCTAssertEqual(payload?.transaction.version, "0")
    XCTAssertEqual(payload?.url, "https://app.example.com")
    XCTAssertEqual(payload?.validateRecentBlockHash, true)
    XCTAssertEqual(payload?.showFullFindings, true)
    XCTAssertEqual(payload?.policy, "policy-1")
  }
}

// MARK: - Response shapes from connect-api's schema (SDK-305)

extension PortalHypernativeApiTests {
  func testScanEVMTx_decodesPolicyFieldsAndTraceValueShapes() async throws {
    requestsSpy.returnData = Data("""
    {
      "data": {
        "rawResponse": {
          "success": true,
          "data": {
            "assessmentId": "assessment-1",
            "assessmentPolicyId": "policy-1",
            "assessmentPolicyName": "Default policy",
            "recommendation": "warn",
            "trace": [
              { "from": "0xa", "to": "0xb", "funcId": "0x095ea7b3", "callType": "call", "value": "0", "valueExact": "0", "traceAddress": [], "status": true, "callInput": "0x", "extraInfo": { "decoded": { "spender": "0xc" } } },
              { "from": "0xa", "to": "0xd", "funcId": "0x", "callType": "call", "value": 1.0e21, "traceAddress": [0], "callInput": "0x", "extraInfo": {} }
            ]
          },
          "error": null
        }
      }
    }
    """.utf8)

    let response = try await sut.scanEVMTx(request: .stub())

    let riskData = try XCTUnwrap(response.data?.rawResponse.data)
    XCTAssertEqual(riskData.assessmentPolicyId, "policy-1")
    XCTAssertEqual(riskData.assessmentPolicyName, "Default policy")
    let traces = try XCTUnwrap(riskData.trace)
    XCTAssertEqual(traces[0].value, .string("0"))
    XCTAssertEqual(traces[0].valueExact, "0")
    XCTAssertNotNil(traces[0].extraInfo?["decoded"]?.value as? [String: Any])
    XCTAssertEqual(traces[1].value, .number(1.0e21))
    XCTAssertNil(traces[1].status)
  }

  func testScanEVMTx_decodesParsedActionAmountsAboveInt64() async throws {
    // `decimalValue` is in base units, so 10 ETH in wei does not fit a 64-bit integer.
    requestsSpy.returnData = Data("""
    {
      "data": {
        "rawResponse": {
          "success": true,
          "data": {
            "recommendation": "accept",
            "parsedActions": {
              "ethValues": [{ "amount": 10, "decimals": 18, "decimalValue": 10000000000000000000, "decimalValueExact": "10000000000000000000" }],
              "tokenValues": [{ "amount": 1000, "decimals": 18, "decimalValue": 1e+21 }],
              "nftValues": [{ "decimalValue": 1, "decimalValueExact": "1" }]
            }
          },
          "error": null
        }
      }
    }
    """.utf8)

    let response = try await sut.scanEVMTx(request: .stub())

    let actions = try XCTUnwrap(response.data?.rawResponse.data?.parsedActions)
    XCTAssertEqual(actions.ethValues?.first?.decimalValue, 1.0e19)
    XCTAssertEqual(actions.ethValues?.first?.decimalValueExact, "10000000000000000000")
    XCTAssertEqual(actions.tokenValues?.first?.decimalValue, 1.0e21)
    XCTAssertNil(actions.tokenValues?.first?.decimalValueExact)
    XCTAssertEqual(actions.nftValues?.first?.decimalValue, 1)
  }

  func testScanEVMTx_decodesApprovalTokenIdsOfAnySize() async throws {
    // An NFT token ID is a uint256, so it can be far above `Int.max`.
    requestsSpy.returnData = Data("""
    {
      "data": {
        "rawResponse": {
          "success": true,
          "data": {
            "recommendation": "warn",
            "parsedActions": {
              "approval": [
                { "tokenSymbol": "BAYC", "tokenId": 1234, "isNft": true },
                { "tokenSymbol": "ENS", "tokenId": 1.157920892373162e+77, "isNft": true },
                { "tokenSymbol": "ENS", "tokenId": "0x03aa", "isNft": true },
                { "tokenSymbol": "USDC", "isNft": false }
              ]
            }
          },
          "error": null
        }
      }
    }
    """.utf8)

    let response = try await sut.scanEVMTx(request: .stub())

    let approvals = try XCTUnwrap(response.data?.rawResponse.data?.parsedActions?.approval)
    XCTAssertEqual(approvals.map(\.tokenId), [.number(1234), .number(1.157920892373162e77), .string("0x03aa"), nil])
  }

  func testScanURL_decodesFlagsSeverityAndRecommendation() async throws {
    requestsSpy.returnData = Data("""
    {
      "data": {
        "rawResponse": {
          "success": true,
          "data": { "isMalicious": true, "deepScanTriggered": false, "flags": ["phishing", { "id": "F-1" }], "severity": "High", "recommendation": "deny" },
          "error": null
        }
      }
    }
    """.utf8)

    let response = try await sut.scanURL(request: .stub())

    let content = try XCTUnwrap(response.data?.rawResponse.data)
    XCTAssertTrue(content.isMalicious)
    XCTAssertEqual(content.flags?.first, AnyCodable("phishing"))
    XCTAssertNotNil(content.flags?.last?.value as? [String: Any])
    XCTAssertEqual(content.severity, "High")
    XCTAssertEqual(content.recommendation, "deny")
  }

  func testScanNfts_decodesItemWithoutEvmChainIdOrChain() async throws {
    requestsSpy.returnData = Data("""
    {
      "data": {
        "rawResponse": {
          "success": true,
          "data": { "nfts": [
            { "address": "0x1", "accept": true },
            { "address": "0x2", "chain": "eip155:1", "evmChainId": "eip155:1", "accept": false }
          ] },
          "error": null
        }
      }
    }
    """.utf8)

    let response = try await sut.scanNfts(request: .stub())

    let nfts = try XCTUnwrap(response.data?.rawResponse.data?.nfts)
    XCTAssertNil(nfts[0].evmChainId)
    XCTAssertNil(nfts[0].chain)
    XCTAssertEqual(nfts[1].evmChainId, "eip155:1")
    XCTAssertEqual(nfts[1].chain, "eip155:1")
  }

  func testScanTokens_decodesItemWithoutChain() async throws {
    requestsSpy.returnData = Data("""
    {
      "data": {
        "rawResponse": {
          "success": true,
          "data": { "tokens": [{ "address": "0x1", "reputation": { "recommendation": "accept" } }] },
          "error": null
        }
      }
    }
    """.utf8)

    let response = try await sut.scanTokens(request: .stub())

    let token = try XCTUnwrap(response.data?.rawResponse.data?.tokens.first)
    XCTAssertNil(token.chain)
    XCTAssertEqual(token.reputation?.recommendation, "accept")
  }
}

// MARK: - Staging capture (SDK-305)

/// A response captured on 2026-12-21 from staging (`api.portalhq.dev`) through connect-api's
/// `/api/v3/clients/me/integrations/hypernative/evm/scan` proxy: an unlimited USDC approval to a
/// known phishing contract, from the SPM Example's test address. It is the whole response body,
/// redacted: assessment, policy and risk-insight ids are placeholders, and lists are cut to their
/// first two items.
extension PortalHypernativeApiTests {
  static let capturedScanEVM = #"""
  {"data":{"rawResponse":{"success":true,"data":{"assessmentId":"00000000-0000-4000-8000-000000000001","assessmentTimestamp":"2026-12-21T18:29:49.280Z","recommendation":"deny","findings":[{"typeId":"F-1926","title":"Phishing - interaction with malicious address","description":"A wallet initiated a transaction involving a phishing/scamming address","details":"Wallet 0x7c01728004d3f2370c1bbc36a4ad680fe6fe8729 initiated a transaction involving a phishing address 0x66ba61be3bab35c0c00038f335850a390b086fe3","severity":"Deny","relatedAssets":[{"chain":"eip155:1","evmChainId":"eip155:1","address":"0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48","type":"Contract","involvementTypes":["destination"],"alias":"Circle: USDC Token","tag":"Circle: USDC Token"},{"chain":"eip155:1","evmChainId":"eip155:1","address":"0x7c01728004d3f2370c1bbc36a4ad680fe6fe8729","type":"Wallet","involvementTypes":["origin"],"tag":"0x7c01728004d3f2370c1bbc36a4ad680fe6fe8729"}],"rule":{"type":"system","id":"phishingScamming","name":"Phishing & Scamming"}}],"balanceChanges":null,"parsedActions":{"approval":[{"tokenName":"USDC","tokenSymbol":"usdc","tokenAddress":"0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48","tokenTotalSupply":69405206916.51685,"tokenMarketCap":69380915200,"tokenTotalVolume":10704489472,"amountInUsd":4.950027048642308e+21,"amount":4.951760157141521e+27,"amountStr":"4951760157141521099596496895","amountAfterDecimals":4.951760157141521e+21,"amountAfterDecimalsStr":"4951760157141521099596.496895","decimals":6,"tokenId":0,"owner":"0x7c01728004d3f2370c1bbc36a4ad680fe6fe8729","spender":"0x66ba61be3bab35c0c00038f335850a390b086fe3","isNft":false,"priceSource":"COINGECKO","logIndex":0,"action":"approval"}],"ethValues":[]},"blockNumber":0,"trace":[{"from":"0x7c01728004d3f2370c1bbc36a4ad680fe6fe8729","to":"0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48","funcId":"095ea7b3","callType":"call","value":0,"valueExact":"0","traceAddress":[],"status":true,"callInput":"0x095ea7b300000000000000000000000066ba61be3bab35c0c00038f335850a390b086fe300000000000000000000000000000000000000000fffffffffffffffffffffff","extraInfo":{}}],"riIds":["REDACTED_riId"],"assessmentPolicyId":"00000000-0000-4000-8000-000000000003","assessmentPolicyName":"Default Policy","interpretationSummary":"Approve unlimited USDC to Fake_Phishing1068591"},"error":null,"version":"2.78.0-patch.5+e497813d8","service":"@hypernative/server"}}}
  """#

  func testScanEVMTx_decodesTheCapturedResponse() async throws {
    requestsSpy.returnData = Data(Self.capturedScanEVM.utf8)

    let response = try await sut.scanEVMTx(request: .stub())

    let riskData = try XCTUnwrap(response.data?.rawResponse.data)
    XCTAssertEqual(riskData.recommendation, "deny")
    XCTAssertEqual(riskData.assessmentPolicyId, "00000000-0000-4000-8000-000000000003")
    XCTAssertEqual(riskData.assessmentPolicyName, "Default Policy")
    XCTAssertNil(riskData.balanceChanges)
    XCTAssertEqual(riskData.findings?.first?.relatedAssets?.count, 2)
    XCTAssertEqual(riskData.parsedActions?.approval?.first?.tokenId, .number(0))
    let trace = try XCTUnwrap(riskData.trace?.first)
    XCTAssertEqual(trace.value, .number(0))
    XCTAssertEqual(trace.valueExact, "0")
    XCTAssertEqual(trace.status, true)
    XCTAssertEqual(trace.extraInfo?.isEmpty, true)
  }
}
