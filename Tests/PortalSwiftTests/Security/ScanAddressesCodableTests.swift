//
//  ScanAddressesCodableTests.swift
//  PortalSwiftTests
//
//  Created by Ahmed Ragab
//

import AnyCodable
import Foundation
@testable import PortalSwift
import XCTest

final class ScanAddressesCodableTests: XCTestCase {
  var decoder: JSONDecoder!

  override func setUpWithError() throws {
    try super.setUpWithError()
    decoder = JSONDecoder()
  }

  override func tearDownWithError() throws {
    decoder = nil
    try super.tearDownWithError()
  }
}

// MARK: - Regression Tests for Partial Backend Payloads

extension ScanAddressesCodableTests {
  /// Regression test: backend may omit `totalIncomingUsd`, `totalOutgoingUsd`,
  /// `policyId`, `timestamp`, and may return an empty `flags` array (or omit it
  /// entirely) for items with `recommendation: "Approve"`. Decoding must not
  /// throw `keyNotFound` for any of these fields.
  func test_scanAddressesResponse_decodesItemWithMissingOptionalFields() throws {
    let json = Data("""
    {
      "data": {
        "rawResponse": [
          {
            "address": "0x2753a0d37a2ad09be3ccc0afcb650bea8ea57a8f",
            "recommendation": "Approve",
            "severity": "N/A",
            "flags": []
          }
        ]
      }
    }
    """.utf8)

    let response = try decoder.decode(ScanAddressesResponse.self, from: json)

    let item = try XCTUnwrap(response.data?.rawResponse.first)
    XCTAssertEqual(item.address, "0x2753a0d37a2ad09be3ccc0afcb650bea8ea57a8f")
    XCTAssertEqual(item.recommendation, "Approve")
    XCTAssertEqual(item.severity, "N/A")
    XCTAssertNil(item.totalIncomingUsd)
    XCTAssertNil(item.totalOutgoingUsd)
    XCTAssertNil(item.policyId)
    XCTAssertNil(item.timestamp)
    XCTAssertEqual(item.flags?.count, 0)
  }

  /// Regression test: `flags` itself may be omitted (not just empty).
  func test_scanAddressesResponse_decodesItemWithOmittedFlags() throws {
    let json = Data("""
    {
      "data": {
        "rawResponse": [
          {
            "address": "0xabc",
            "recommendation": "Approve",
            "severity": "N/A"
          }
        ]
      }
    }
    """.utf8)

    let response = try decoder.decode(ScanAddressesResponse.self, from: json)
    let item = try XCTUnwrap(response.data?.rawResponse.first)
    XCTAssertNil(item.flags)
  }

  /// Regression test: a fully-populated "Deny" item (with the newly added
  /// fields `totalOutgoingUsd`, exposure `direction`/`severity`, and
  /// flagged-interaction `entityId`/`entityName`/`severity`) decodes and
  /// preserves all values.
  func test_scanAddressesResponse_decodesFullyPopulatedDenyItem() throws {
    let json = Data("""
    {
      "data": {
        "rawResponse": [
          {
            "address": "0x31c05d73f2333b5a176cfdbb7c5ef96ec7bb04ac",
            "recommendation": "Deny",
            "severity": "High",
            "totalIncomingUsd": 898761.6875,
            "totalOutgoingUsd": 2149675.75,
            "policyId": "ac938c22-4a3b-4f6c-9c1a-e9e7c7e9113d",
            "timestamp": "2026-05-13T23:09:19.506Z",
            "flags": [
              {
                "title": "Related to Mixing Services",
                "flagId": "RF1510",
                "chain": "eip155:1",
                "severity": "High",
                "events": [],
                "lastUpdate": "2023-12-28T21:05:35Z",
                "exposures": [
                  {
                    "exposurePortion": 0.8854220719626247,
                    "exposureType": "direct",
                    "totalExposureUsd": 795783.435546875,
                    "flaggedInteractions": [
                      {
                        "address": "0xa160cdab225685da1d56aa342ad8841c3b53f291",
                        "chain": "eip155:1",
                        "alias": "Tornado.Cash: 100 ETH",
                        "minHop": 1,
                        "totalExposureUsd": 705959,
                        "entityId": "147b88c2-e008-4c1b-89d2-d08ea9e13e77",
                        "entityName": "Tornado.Cash",
                        "severity": "High"
                      }
                    ],
                    "direction": "incoming",
                    "severity": "High"
                  }
                ]
              }
            ]
          }
        ]
      }
    }
    """.utf8)

    let response = try decoder.decode(ScanAddressesResponse.self, from: json)
    let item = try XCTUnwrap(response.data?.rawResponse.first)

    XCTAssertEqual(item.totalIncomingUsd, 898761.6875)
    XCTAssertEqual(item.totalOutgoingUsd, 2149675.75)
    XCTAssertEqual(item.policyId, "ac938c22-4a3b-4f6c-9c1a-e9e7c7e9113d")
    XCTAssertEqual(item.timestamp, "2026-05-13T23:09:19.506Z")

    let flag = try XCTUnwrap(item.flags?.first)
    XCTAssertEqual(flag.flagId, "RF1510")
    XCTAssertEqual(flag.chain, "eip155:1")
    XCTAssertEqual(flag.events?.count, 0)

    let exposure = try XCTUnwrap(flag.exposures.first)
    XCTAssertEqual(exposure.exposurePortion, 0.8854220719626247)
    XCTAssertEqual(exposure.direction, "incoming")
    XCTAssertEqual(exposure.severity, "High")

    let interaction = try XCTUnwrap(exposure.flaggedInteractions.first)
    XCTAssertEqual(interaction.address, "0xa160cdab225685da1d56aa342ad8841c3b53f291")
    XCTAssertEqual(interaction.chain, "eip155:1")
    XCTAssertEqual(interaction.alias, "Tornado.Cash: 100 ETH")
    XCTAssertEqual(interaction.entityId, "147b88c2-e008-4c1b-89d2-d08ea9e13e77")
    XCTAssertEqual(interaction.entityName, "Tornado.Cash")
    XCTAssertEqual(interaction.severity, "High")
  }

  /// Regression test: the full multi-item payload from SDK-136 (one Deny item
  /// with full flags, one Approve item with no flags/policyId/timestamp/totals)
  /// decodes successfully.
  func test_scanAddressesResponse_decodesMixedDenyAndApprovePayload() throws {
    let json = Data("""
    {
      "data": {
        "rawResponse": [
          {
            "address": "0x31c05d73f2333b5a176cfdbb7c5ef96ec7bb04ac",
            "recommendation": "Deny",
            "severity": "High",
            "totalIncomingUsd": 898761.6875,
            "totalOutgoingUsd": 2149675.75,
            "policyId": "ac938c22-4a3b-4f6c-9c1a-e9e7c7e9113d",
            "timestamp": "2026-05-13T23:09:19.506Z",
            "flags": []
          },
          {
            "address": "0x2753a0d37a2ad09be3ccc0afcb650bea8ea57a8f",
            "recommendation": "Approve",
            "severity": "N/A",
            "policyId": "ac938c22-4a3b-4f6c-9c1a-e9e7c7e9113d",
            "timestamp": "2026-05-13T23:09:19.506Z",
            "flags": []
          }
        ]
      }
    }
    """.utf8)

    let response = try decoder.decode(ScanAddressesResponse.self, from: json)
    let items = try XCTUnwrap(response.data?.rawResponse)

    XCTAssertEqual(items.count, 2)
    XCTAssertEqual(items[0].recommendation, "Deny")
    XCTAssertEqual(items[1].recommendation, "Approve")
    XCTAssertNil(items[1].totalIncomingUsd)
    XCTAssertNil(items[1].totalOutgoingUsd)
  }
}

// MARK: - Fields added in SDK-305

extension ScanAddressesCodableTests {
  func test_scanAddressesResponse_decodesItemIdsAndEventAliasAndTraceType() throws {
    let json = """
    {
      "data": {
        "rawResponse": [{
          "address": "0x31c05d73f2333b5a176cfdbb7c5ef96ec7bb04ac",
          "recommendation": "Deny",
          "severity": "High",
          "policyId": "policy-1",
          "timestamp": "2026-12-01T00:00:00Z",
          "id": "screening-1",
          "entityId": "entity-1",
          "entityName": "Example Exchange",
          "flags": [{
            "title": "Interaction with a flagged address",
            "flagId": "F-1101",
            "chain": "eip155:1",
            "severity": "High",
            "events": [{
              "eventId": "event-1",
              "address": "0x31c05d73f2333b5a176cfdbb7c5ef96ec7bb04ac",
              "chain": "eip155:1",
              "flagId": "F-1101",
              "timestampEvent": "2026-11-30T00:00:00Z",
              "source": "hypernative",
              "alias": "Example Exchange Hot Wallet",
              "traceType": "direct"
            }],
            "exposures": []
          }]
        }]
      }
    }
    """

    let response = try decoder.decode(ScanAddressesResponse.self, from: Data(json.utf8))

    let item = try XCTUnwrap(response.data?.rawResponse.first)
    XCTAssertEqual(item.id, "screening-1")
    XCTAssertEqual(item.entityId, "entity-1")
    XCTAssertEqual(item.entityName, "Example Exchange")
    let event = try XCTUnwrap(item.flags?.first?.events?.first)
    XCTAssertEqual(event.alias, "Example Exchange Hot Wallet")
    XCTAssertEqual(event.traceType, "direct")
  }

  func test_scanAddressesResponse_decodesItemWithoutIdsAndEventWithoutAliasOrTraceType() throws {
    let json = """
    {
      "data": {
        "rawResponse": [{
          "address": "0x2753a0d37a2ad09be3ccc0afcb650bea8ea57a8f",
          "recommendation": "Approve",
          "severity": "N/A",
          "entityId": null,
          "entityName": null,
          "flags": [{
            "title": "Flag",
            "flagId": "F-1",
            "severity": "Low",
            "events": [{ "eventId": "event-1", "source": "hypernative" }],
            "exposures": []
          }]
        }]
      }
    }
    """

    let item = try XCTUnwrap(decoder.decode(ScanAddressesResponse.self, from: Data(json.utf8)).data?.rawResponse.first)

    XCTAssertNil(item.id)
    XCTAssertNil(item.entityId)
    XCTAssertNil(item.entityName)
    XCTAssertNil(item.flags?.first?.events?.first?.alias)
    XCTAssertNil(item.flags?.first?.events?.first?.traceType)
  }
}

// MARK: - Staging capture (SDK-305)

/// A response captured on 2026-12-21 from staging (`api.portalhq.dev`) through connect-api's
/// `/api/v3/clients/me/integrations/hypernative/addresses/scan` proxy, for two public addresses.
/// It is the whole response body, redacted: item and policy ids are placeholders, and lists are
/// cut to their first two items.
extension ScanAddressesCodableTests {
  static let capturedScanAddresses = #"""
  {"data":{"rawResponse":[{"id":"00000000-0000-4000-8000-000000000001","address":"0x31c05d73f2333b5a176cfdbb7c5ef96ec7bb04ac","recommendation":"Deny","severity":"High","totalIncomingUsd":863957.6173053561,"totalOutgoingUsd":2114823.2094358453,"policyId":"00000000-0000-4000-8000-000000000003","timestamp":"2026-12-21T18:29:47.828Z","flags":[{"title":"Related to Mixer address","flagId":"RF1510","chain":"eip155:1","severity":"High","events":[],"lastUpdate":"2025-07-09T08:51:11Z","exposures":[{"exposurePortion":0.9210908284853275,"exposureType":"direct","totalExposureUsd":795783.4375,"flaggedInteractions":[{"address":"0x910cbd523d972eb0a6f4cae4618ad62622b39dbf","chain":"eip155:1","alias":"Tornado.cash","minHop":1,"totalExposureUsd":89824.4375,"entityId":"790","entityName":"Tornado.Cash","severity":"Medium"},{"address":"0xa160cdab225685da1d56aa342ad8841c3b53f291","chain":"eip155:1","alias":"Tornado.cash","minHop":1,"totalExposureUsd":705959,"entityId":"790","entityName":"Tornado.Cash","severity":"High"}],"direction":"incoming","severity":"High"}]},{"title":"Related to Instant Exchange","flagId":"RF1713","chain":"eip155:1","severity":"Low","events":[],"lastUpdate":"2025-07-09T08:51:11Z","exposures":[{"exposurePortion":0.01391895933111182,"exposureType":"indirect","totalExposureUsd":29436.138244628906,"flaggedInteractions":[{"address":"0x67a6707d5d981bd5d95291a25ada2de11e0916db","chain":"eip155:1","alias":"FixedFloat","minHop":2,"totalExposureUsd":6743.0400390625,"entityId":"38","entityName":"Fixedfloat","severity":"Low"},{"address":"0x684334b64a2b6ffeed36d6eb1b6f32720a40451b","chain":"eip155:1","alias":"FixedFloat","minHop":2,"totalExposureUsd":6772.52001953125,"entityId":"38","entityName":"Fixedfloat","severity":"Low"}],"direction":"outgoing","severity":"Low"}]}]},{"id":"00000000-0000-4000-8000-000000000002","address":"0x2753a0d37a2ad09be3ccc0afcb650bea8ea57a8f","recommendation":"Approve","severity":"N/A","policyId":"00000000-0000-4000-8000-000000000003","timestamp":"2026-12-21T18:29:47.828Z","flags":[]}]}}
  """#

  func test_capturedScanAddresses_decodes() throws {
    let items = try XCTUnwrap(decoder.decode(ScanAddressesResponse.self, from: Data(Self.capturedScanAddresses.utf8)).data?.rawResponse)

    XCTAssertEqual(items.map(\.id), ["00000000-0000-4000-8000-000000000001", "00000000-0000-4000-8000-000000000002"])
    XCTAssertEqual(items[0].recommendation, "Deny")
    XCTAssertEqual(items[1].severity, "N/A")
    XCTAssertEqual(items[1].flags?.isEmpty, true)
    // Hypernative sends the entity on each flagged interaction here, not on the item.
    XCTAssertNil(items[0].entityId)
    XCTAssertNil(items[0].entityName)
    let interaction = try XCTUnwrap(items[0].flags?.first?.exposures.first?.flaggedInteractions.first)
    XCTAssertEqual(interaction.alias, "Tornado.cash")
    XCTAssertEqual(interaction.entityId, "790")
    XCTAssertEqual(interaction.entityName, "Tornado.Cash")
  }
}
