//
//  ScanEip712CodableTests.swift
//  PortalSwiftTests
//
//  Created by Ahmed Ragab
//

import AnyCodable
import Foundation
@testable import PortalSwift
import XCTest

final class ScanEip712CodableTests: XCTestCase {
  var encoder: JSONEncoder!
  var decoder: JSONDecoder!

  override func setUpWithError() throws {
    try super.setUpWithError()
    encoder = JSONEncoder()
    decoder = JSONDecoder()
  }

  override func tearDownWithError() throws {
    encoder = nil
    decoder = nil
    try super.tearDownWithError()
  }
}

// MARK: - ScanEip712Trace Codable Tests

extension ScanEip712CodableTests {
  func test_scanEip712Trace_encodesAndDecodesCorrectly() throws {
    // Given
    let trace = ScanEip712Trace.stub(
      funcId: "0x095ea7b3",
      callType: "call",
      value: .number(0),
      traceAddress: [0],
      status: true,
      callInput: "0xabcdef",
      extraInfo: ["key": "value"]
    )

    // When
    let data = try encoder.encode(trace)
    let decoded = try decoder.decode(ScanEip712Trace.self, from: data)

    // Then
    XCTAssertEqual(decoded.from, trace.from)
    XCTAssertEqual(decoded.to, trace.to)
    XCTAssertEqual(decoded.funcId, "0x095ea7b3")
    XCTAssertEqual(decoded.callType, "call")
    XCTAssertEqual(decoded.value, .number(0))
    XCTAssertEqual(decoded.traceAddress, [0])
    XCTAssertEqual(decoded.status, true)
    XCTAssertEqual(decoded.callInput, "0xabcdef")
    XCTAssertEqual(decoded.extraInfo?["key"], "value")
  }

  func test_scanEip712Trace_decodesWithoutFromAndTo() throws {
    // Given: trace JSON missing the now-optional `from` and `to` fields
    let json = """
    {
      "funcId": "0xdeadbeef",
      "callType": "call",
      "status": true
    }
    """.data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanEip712Trace.self, from: json)

    // Then
    XCTAssertNil(decoded.from)
    XCTAssertNil(decoded.to)
    XCTAssertEqual(decoded.funcId, "0xdeadbeef")
    XCTAssertEqual(decoded.callType, "call")
    XCTAssertEqual(decoded.status, true)
  }

  func test_scanEip712Trace_decodesWithExplicitNullFromAndTo() throws {
    // Given: trace JSON where from/to are explicit null
    let json = """
    {
      "from": null,
      "to": null,
      "funcId": "0x095ea7b3"
    }
    """.data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanEip712Trace.self, from: json)

    // Then
    XCTAssertNil(decoded.from)
    XCTAssertNil(decoded.to)
    XCTAssertEqual(decoded.funcId, "0x095ea7b3")
  }

  func test_scanEip712Trace_roundTripsWithNilFromAndTo() throws {
    // Given
    let trace = ScanEip712Trace.stub(from: nil, to: nil, funcId: "0x095ea7b3")

    // When
    let data = try encoder.encode(trace)
    let decoded = try decoder.decode(ScanEip712Trace.self, from: data)

    // Then
    XCTAssertNil(decoded.from)
    XCTAssertNil(decoded.to)
    XCTAssertEqual(decoded.funcId, "0x095ea7b3")
  }
}

// MARK: - ScanEip712Response Codable Tests

extension ScanEip712CodableTests {
  func test_scanEip712Response_encodesAndDecodesCorrectly() throws {
    // Given
    let response = ScanEip712Response.stub()

    // When
    let data = try encoder.encode(response)
    let decoded = try decoder.decode(ScanEip712Response.self, from: data)

    // Then
    XCTAssertNotNil(decoded.data)
    XCTAssertEqual(decoded.data?.rawResponse.success, true)
    XCTAssertEqual(decoded.data?.rawResponse.data?.recommendation, "accept")
    XCTAssertNil(decoded.error)
  }

  func test_scanEip712Response_withTraceContainingNilFromAndTo() throws {
    // Given: full response containing a trace with optional from/to set to nil
    let trace = ScanEip712Trace.stub(from: nil, to: nil, funcId: "0xabc")
    let riskData = ScanEip712RiskData.stub(trace: [trace])
    let rawResponse = ScanEip712RawResponse.stub(data: riskData)
    let response = ScanEip712Response(data: ScanEip712Data(rawResponse: rawResponse), error: nil)

    // When
    let data = try encoder.encode(response)
    let decoded = try decoder.decode(ScanEip712Response.self, from: data)

    // Then
    let decodedTrace = decoded.data?.rawResponse.data?.trace?.first
    XCTAssertNotNil(decodedTrace)
    XCTAssertNil(decodedTrace?.from)
    XCTAssertNil(decodedTrace?.to)
    XCTAssertEqual(decodedTrace?.funcId, "0xabc")
  }
}

// MARK: - Shapes from connect-api's schema (SDK-305)

extension ScanEip712CodableTests {
  func test_scanEip712Response_decodesPolicyFieldsAndTraceValueShapes() throws {
    let json = """
    {
      "data": {
        "rawResponse": {
          "success": true,
          "data": {
            "assessmentId": "assessment-1",
            "assessmentPolicyId": "policy-1",
            "assessmentPolicyName": "Default policy",
            "recommendation": "accept",
            "trace": [
              { "from": "0xa", "to": "0xb", "callType": "call", "value": "1000000000000000000000", "valueExact": "1000000000000000000000", "status": true, "extraInfo": { "decoded": { "method": "permit" }, "gas": 21000 } },
              { "from": "0xa", "to": "0xc", "callType": "call", "value": 1, "status": false }
            ]
          },
          "error": null
        }
      }
    }
    """

    let riskData = try XCTUnwrap(decoder.decode(ScanEip712Response.self, from: Data(json.utf8)).data?.rawResponse.data)

    XCTAssertEqual(riskData.assessmentPolicyId, "policy-1")
    XCTAssertEqual(riskData.assessmentPolicyName, "Default policy")
    let traces = try XCTUnwrap(riskData.trace)
    XCTAssertEqual(traces[0].value, .string("1000000000000000000000"))
    XCTAssertEqual(traces[0].valueExact, "1000000000000000000000")
    XCTAssertNotNil(traces[0].extraInfo?["decoded"]?.value as? [String: Any])
    XCTAssertEqual(traces[0].extraInfo?["gas"]?.value as? Int, 21000)
    XCTAssertEqual(traces[1].value, .number(1))
    XCTAssertNil(traces[1].valueExact)
    XCTAssertEqual(traces[1].status, false)
  }

  func test_scanEip712Response_decodesApprovalTokenIdsOfAnySize() throws {
    // An NFT token ID is a uint256, so it can be far above `Int.max`.
    let json = """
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
                { "tokenSymbol": "ENS", "tokenId": "0x03aa", "isNft": true }
              ]
            }
          },
          "error": null
        }
      }
    }
    """

    let decoded = try decoder.decode(ScanEip712Response.self, from: Data(json.utf8))
    let reencoded = try decoder.decode(ScanEip712Response.self, from: encoder.encode(decoded))

    let expected: [ScanTraceValue?] = [.number(1234), .number(1.157920892373162e77), .string("0x03aa")]
    XCTAssertEqual(decoded.data?.rawResponse.data?.parsedActions?.approval?.map(\.tokenId), expected)
    XCTAssertEqual(reencoded.data?.rawResponse.data?.parsedActions?.approval?.map(\.tokenId), expected)
  }

  func test_scanTraceValue_reencodesEachShapeToTheSameLiteral() throws {
    for literal in [#""1000""#, "1", "1.5"] {
      let decoded = try decoder.decode(ScanTraceValue.self, from: Data(literal.utf8))
      XCTAssertEqual(try String(decoding: encoder.encode(decoded), as: UTF8.self), literal)
    }
    XCTAssertEqual(try decoder.decode(ScanTraceValue.self, from: Data(#""1000""#.utf8)), .string("1000"))
    XCTAssertEqual(try decoder.decode(ScanTraceValue.self, from: Data("1".utf8)), .number(1))
  }

  func test_scanTraceValue_decodesAnUnexpectedShapeWithoutThrowing() throws {
    for literal in ["true", "[1]", #"{"a":1}"#] {
      XCTAssertEqual(try decoder.decode(ScanTraceValue.self, from: Data(literal.utf8)), .string(""), literal)
    }
  }
}
