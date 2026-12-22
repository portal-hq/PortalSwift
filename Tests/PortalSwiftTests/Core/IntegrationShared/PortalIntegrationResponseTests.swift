//
//  PortalIntegrationResponseTests.swift
//  PortalSwiftTests
//
//  Created by Ahmed Ragab
//

import AnyCodable
@testable import PortalSwift
import XCTest

final class PortalIntegrationResponseTests: XCTestCase {
  private static let url = URL(string: "https://api.portalhq.io/api/v3/clients/me/integrations/example/items")!

  private struct Item: Decodable, Equatable {
    let id: String
  }

  private struct Response: Decodable, Equatable {
    let data: Item
  }

  private func envelopeError(_ body: String) -> PortalRequestsError? {
    do {
      try PortalIntegrationResponse.throwIfErrorEnvelope(Data(body.utf8), url: Self.url)
      return nil
    } catch {
      return error as? PortalRequestsError
    }
  }

  func test_anErrorEnvelope_isThrownAsAClientErrorWithStatus200AndTheWholeBody() {
    let body = #"{"error":"Customer already exists","id":"CUSTOMER_EXISTS","details":{"customerId":"c-1"}}"#

    let error = envelopeError(body)

    XCTAssertEqual(error, .clientError("200 - \(body)", url: Self.url.absoluteString))
    XCTAssertEqual(
      error.flatMap(PortalIntegrationApiErrorBody.parse),
      PortalIntegrationApiErrorBody(
        status: 200,
        id: "CUSTOMER_EXISTS",
        message: "Customer already exists",
        details: ["customerId": AnyCodable("c-1")]
      )
    )
    // A refusal: neither repeated as transient nor treated as possibly processed.
    XCTAssertFalse(YieldXyzRequestFailure.isTransient(error!))
    XCTAssertFalse(YieldXyzRequestFailure.isAmbiguous(error!))
  }

  func test_anyNonNullTopLevelError_isAnEnvelope() {
    let bodies = [
      #"{"error":""}"#,
      #"{"error":false}"#,
      #"{"error":404}"#,
      #"{"error":{"code":"X"}}"#,
      #"{"data":{"id":"x"},"error":"rejected"}"#,
      "  \n{\"error\":\"leading whitespace\"}"
    ]
    for body in bodies {
      XCTAssertEqual(envelopeError(body), .clientError("200 - \(body)", url: Self.url.absoluteString), body)
    }
  }

  func test_otherBodies_areNotEnvelopes() {
    let bodies = [
      "",
      "   ",
      #"{"data":{"id":"x"}}"#,
      #"{"error":null,"data":{"id":"x"}}"#,
      #"{"data":{"error":"nested"}}"#,
      #"[{"error":"in an array"}]"#,
      #""error""#,
      "not json",
      #"{"error":"truncated"#
    ]
    for body in bodies {
      XCTAssertNil(envelopeError(body), body)
    }
  }

  func test_decode_decodesAResponse() throws {
    let response = try PortalIntegrationResponse.decode(Response.self, from: Data(#"{"data":{"id":"x"}}"#.utf8), url: Self.url)

    XCTAssertEqual(response, Response(data: Item(id: "x")))
  }

  func test_decode_failsAnEnvelopeBeforeDecoding() {
    XCTAssertThrowsError(try PortalIntegrationResponse.decode(Response.self, from: Data(#"{"error":"Nope"}"#.utf8), url: Self.url)) {
      XCTAssertEqual($0 as? PortalRequestsError, .clientError(#"200 - {"error":"Nope"}"#, url: Self.url.absoluteString))
    }
  }

  func test_decode_aBodyOfTheWrongShape_isADecodingError() {
    XCTAssertThrowsError(try PortalIntegrationResponse.decode(Response.self, from: Data(#"{"data":{"name":"x"}}"#.utf8), url: Self.url)) {
      XCTAssertTrue($0 is DecodingError, "\($0)")
    }
  }
}
