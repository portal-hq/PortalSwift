//
//  ScanSolanaCodableTests.swift
//  PortalSwiftTests
//
//  Created by Ahmed Ragab
//

import AnyCodable
import Foundation
@testable import PortalSwift
import XCTest

final class ScanSolanaCodableTests: XCTestCase {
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

// MARK: - ScanSolanaRequest Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaRequest_encodesAndDecodesCorrectly() throws {
    // Given
    let request = ScanSolanaRequest.stub()

    // When
    let data = try encoder.encode(request)
    let decoded = try decoder.decode(ScanSolanaRequest.self, from: data)

    // Then
    XCTAssertEqual(decoded.transaction.rawTransaction, request.transaction.rawTransaction)
    XCTAssertEqual(decoded.transaction.version, request.transaction.version)
    XCTAssertEqual(decoded.url, request.url)
    XCTAssertEqual(decoded.validateRecentBlockHash, request.validateRecentBlockHash)
    XCTAssertEqual(decoded.showFullFindings, request.showFullFindings)
    XCTAssertEqual(decoded.policy, request.policy)
  }

  func test_scanSolanaRequest_withAllOptionalFields() throws {
    // Given
    let message = ScanSolanaMessage.stub()
    let transaction = ScanSolanaTransaction(
      message: message,
      signatures: ["sig1", "sig2"],
      rawTransaction: "base64raw",
      version: "0"
    )
    let request = ScanSolanaRequest(
      transaction: transaction,
      url: "https://app.example.com",
      validateRecentBlockHash: true,
      showFullFindings: true,
      policy: "policy-123"
    )

    // When
    let data = try encoder.encode(request)
    let decoded = try decoder.decode(ScanSolanaRequest.self, from: data)

    // Then
    XCTAssertNotNil(decoded.transaction.message)
    XCTAssertEqual(decoded.transaction.message?.accountKeys, message.accountKeys)
    XCTAssertEqual(decoded.transaction.message?.recentBlockhash, message.recentBlockhash)
    XCTAssertEqual(decoded.transaction.signatures, ["sig1", "sig2"])
    XCTAssertEqual(decoded.transaction.rawTransaction, "base64raw")
    XCTAssertEqual(decoded.transaction.version, "0")
    XCTAssertEqual(decoded.url, "https://app.example.com")
    XCTAssertEqual(decoded.validateRecentBlockHash, true)
    XCTAssertEqual(decoded.showFullFindings, true)
    XCTAssertEqual(decoded.policy, "policy-123")
  }

  func test_scanSolanaRequest_decodesWithMinimalTransaction() throws {
    // Given: transaction with only rawTransaction
    let json = """
    {
      "transaction": {
        "rawTransaction": "AQAAAAA..."
      }
    }
    """
    let data = json.data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanSolanaRequest.self, from: data)

    // Then
    XCTAssertNil(decoded.transaction.message)
    XCTAssertNil(decoded.transaction.signatures)
    XCTAssertEqual(decoded.transaction.rawTransaction, "AQAAAAA...")
    XCTAssertNil(decoded.transaction.version)
    XCTAssertNil(decoded.url)
  }
}

// MARK: - ScanSolanaTransaction Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaTransaction_encodesAndDecodesCorrectly() throws {
    // Given
    let transaction = ScanSolanaTransaction.stub(
      message: ScanSolanaMessage.stub(),
      signatures: ["sig1"],
      rawTransaction: "raw123",
      version: "0"
    )

    // When
    let data = try encoder.encode(transaction)
    let decoded = try decoder.decode(ScanSolanaTransaction.self, from: data)

    // Then
    XCTAssertNotNil(decoded.message)
    XCTAssertEqual(decoded.signatures, ["sig1"])
    XCTAssertEqual(decoded.rawTransaction, "raw123")
    XCTAssertEqual(decoded.version, "0")
  }
}

// MARK: - ScanSolanaMessage Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaMessage_encodesAndDecodesCorrectly() throws {
    // Given
    let message = ScanSolanaMessage.stub()

    // When
    let data = try encoder.encode(message)
    let decoded = try decoder.decode(ScanSolanaMessage.self, from: data)

    // Then
    XCTAssertEqual(decoded.accountKeys, message.accountKeys)
    XCTAssertEqual(decoded.header.numRequiredSignatures, message.header.numRequiredSignatures)
    XCTAssertEqual(decoded.instructions.count, message.instructions.count)
    XCTAssertEqual(decoded.recentBlockhash, message.recentBlockhash)
  }

  func test_scanSolanaMessage_withAddressTableLookups() throws {
    // Given
    let lookup = ScanSolanaAddressTableLookup.stub(
      accountKey: "Lookup111111111111111111111111111111111111",
      writableIndexes: [0, 1],
      readonlyIndexes: [2]
    )
    let message = ScanSolanaMessage(
      accountKeys: ["Key1", "Key2"],
      header: ScanSolanaHeader.stub(),
      instructions: [ScanSolanaInstruction.stub()],
      addressTableLookups: [lookup],
      recentBlockhash: "hash123"
    )

    // When
    let data = try encoder.encode(message)
    let decoded = try decoder.decode(ScanSolanaMessage.self, from: data)

    // Then
    XCTAssertEqual(decoded.addressTableLookups?.count, 1)
    XCTAssertEqual(decoded.addressTableLookups?[0].accountKey, "Lookup111111111111111111111111111111111111")
    XCTAssertEqual(decoded.addressTableLookups?[0].writableIndexes, [0, 1])
    XCTAssertEqual(decoded.addressTableLookups?[0].readonlyIndexes, [2])
  }
}

// MARK: - ScanSolanaHeader Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaHeader_encodesAndDecodesCorrectly() throws {
    // Given
    let header = ScanSolanaHeader(
      numReadonlySignedAccounts: 0,
      numReadonlyUnsignedAccounts: 1,
      numRequiredSignatures: 1
    )

    // When
    let data = try encoder.encode(header)
    let decoded = try decoder.decode(ScanSolanaHeader.self, from: data)

    // Then
    XCTAssertEqual(decoded.numReadonlySignedAccounts, 0)
    XCTAssertEqual(decoded.numReadonlyUnsignedAccounts, 1)
    XCTAssertEqual(decoded.numRequiredSignatures, 1)
  }
}

// MARK: - ScanSolanaInstruction Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaInstruction_encodesAndDecodesCorrectly() throws {
    // Given
    let instruction = ScanSolanaInstruction(
      accounts: [0, 1, 2],
      data: "3Bxs4HckZvMeVjXy",
      programIdIndex: 2
    )

    // When
    let data = try encoder.encode(instruction)
    let decoded = try decoder.decode(ScanSolanaInstruction.self, from: data)

    // Then
    XCTAssertEqual(decoded.accounts, [0, 1, 2])
    XCTAssertEqual(decoded.data, "3Bxs4HckZvMeVjXy")
    XCTAssertEqual(decoded.programIdIndex, 2)
  }
}

// MARK: - ScanSolanaAddressTableLookup Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaAddressTableLookup_encodesAndDecodesCorrectly() throws {
    // Given
    let lookup = ScanSolanaAddressTableLookup(
      accountKey: "ATokenGPvbdGVxr1b2hvZbsiqW5xWH25efTNsLJA8knL",
      writableIndexes: [0, 1],
      readonlyIndexes: [2, 3]
    )

    // When
    let data = try encoder.encode(lookup)
    let decoded = try decoder.decode(ScanSolanaAddressTableLookup.self, from: data)

    // Then
    XCTAssertEqual(decoded.accountKey, "ATokenGPvbdGVxr1b2hvZbsiqW5xWH25efTNsLJA8knL")
    XCTAssertEqual(decoded.writableIndexes, [0, 1])
    XCTAssertEqual(decoded.readonlyIndexes, [2, 3])
  }
}

// MARK: - ScanSolanaResponse Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaResponse_encodesAndDecodesCorrectly() throws {
    // Given
    let response = ScanSolanaResponse.stub()

    // When
    let data = try encoder.encode(response)
    let decoded = try decoder.decode(ScanSolanaResponse.self, from: data)

    // Then
    XCTAssertNotNil(decoded.data)
    XCTAssertEqual(decoded.data?.rawResponse.success, true)
    XCTAssertEqual(decoded.data?.rawResponse.data?.recommendation, "accept")
    XCTAssertNil(decoded.error)
  }

  func test_scanSolanaResponse_withError() throws {
    // Given
    let response = ScanSolanaResponse(data: nil, error: "Scan failed")

    // When
    let data = try encoder.encode(response)
    let decoded = try decoder.decode(ScanSolanaResponse.self, from: data)

    // Then
    XCTAssertNil(decoded.data)
    XCTAssertEqual(decoded.error, "Scan failed")
  }

  func test_scanSolanaResponse_withFullRiskData() throws {
    // Given
    let finding = ScanSolanaFinding.stub()
    let asset = ScanSolanaAsset.stub()
    let riskData = ScanSolanaRiskData.stub(
      recommendation: "deny",
      findings: [finding],
      involvedAssets: [asset],
      trace: [ScanSolanaTrace.stub()]
    )
    let rawResponse = ScanSolanaRawResponse.stub(data: riskData)
    let response = ScanSolanaResponse(data: ScanSolanaData(rawResponse: rawResponse), error: nil)

    // When
    let data = try encoder.encode(response)
    let decoded = try decoder.decode(ScanSolanaResponse.self, from: data)

    // Then
    XCTAssertEqual(decoded.data?.rawResponse.data?.recommendation, "deny")
    XCTAssertEqual(decoded.data?.rawResponse.data?.findings?.count, 1)
    XCTAssertEqual(decoded.data?.rawResponse.data?.involvedAssets?.count, 1)
    XCTAssertEqual(decoded.data?.rawResponse.data?.trace?.count, 1)
  }

  func test_scanSolanaResponse_decodesWithNilOptionals() throws {
    // Given
    let json = """
    {
      "data": {
        "rawResponse": {
          "success": true,
          "data": {
            "recommendation": "accept"
          }
        }
      }
    }
    """
    let data = json.data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanSolanaResponse.self, from: data)

    // Then
    XCTAssertTrue(decoded.data?.rawResponse.success ?? false)
    XCTAssertEqual(decoded.data?.rawResponse.data?.recommendation, "accept")
    XCTAssertNil(decoded.data?.rawResponse.data?.assessmentId)
    XCTAssertNil(decoded.data?.rawResponse.data?.findings)
    XCTAssertNil(decoded.error)
  }
}

// MARK: - ScanSolanaTraceCallInputInfo (Polymorphic) Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaTraceCallInputInfo_decodesString() throws {
    // Given: info as string
    let json = """
    {
      "type": "transfer",
      "info": "K17Tvf"
    }
    """
    let data = json.data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanSolanaTraceCallInput.self, from: data)

    // Then
    XCTAssertEqual(decoded.type, "transfer")
    if case .string(let value)? = decoded.info {
      XCTAssertEqual(value, "K17Tvf")
    } else {
      XCTFail("Expected .string case, got \(String(describing: decoded.info))")
    }
  }

  func test_scanSolanaTraceCallInputInfo_decodesTransferObject() throws {
    // Given: info as object
    let json = """
    {
      "type": "transfer",
      "info": {
        "source": "Src111111111111111111111111111111111111111",
        "destination": "Dst111111111111111111111111111111111111111",
        "lamports": 5000000
      }
    }
    """
    let data = json.data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanSolanaTraceCallInput.self, from: data)

    // Then
    XCTAssertEqual(decoded.type, "transfer")
    if case .transfer(let transfer)? = decoded.info {
      XCTAssertEqual(transfer.source, "Src111111111111111111111111111111111111111")
      XCTAssertEqual(transfer.destination, "Dst111111111111111111111111111111111111111")
      XCTAssertEqual(transfer.lamports, 5_000_000)
    } else {
      XCTFail("Expected .transfer case, got \(String(describing: decoded.info))")
    }
  }

  func test_scanSolanaTraceCallInputInfo_encodesString() throws {
    // Given
    let callInput = ScanSolanaTraceCallInput(type: "transfer", info: .string("K17Tvf"))

    // When
    let data = try encoder.encode(callInput)
    let decoded = try decoder.decode(ScanSolanaTraceCallInput.self, from: data)

    // Then
    XCTAssertEqual(decoded.type, "transfer")
    if case .string(let value)? = decoded.info {
      XCTAssertEqual(value, "K17Tvf")
    } else {
      XCTFail("Expected .string case after round-trip, got \(String(describing: decoded.info))")
    }
  }

  func test_scanSolanaTraceCallInputInfo_encodesTransfer() throws {
    // Given
    let transfer = ScanSolanaTransferInfo(source: "Src", destination: "Dst", lamports: 1000)
    let callInput = ScanSolanaTraceCallInput(type: "transfer", info: .transfer(transfer))

    // When
    let data = try encoder.encode(callInput)
    let decoded = try decoder.decode(ScanSolanaTraceCallInput.self, from: data)

    // Then
    if case .transfer(let decodedTransfer)? = decoded.info {
      XCTAssertEqual(decodedTransfer.source, "Src")
      XCTAssertEqual(decodedTransfer.destination, "Dst")
      XCTAssertEqual(decodedTransfer.lamports, 1000)
    } else {
      XCTFail("Expected .transfer case after round-trip, got \(String(describing: decoded.info))")
    }
  }
}

// MARK: - ScanSolanaTrace Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaTrace_encodesAndDecodesCorrectly() throws {
    // Given
    let callInput = ScanSolanaTraceCallInput(type: "transfer", info: .string("K17Tvf"))
    let trace = ScanSolanaTrace.stub(
      callInput: callInput,
      extraInfo: ["key": "value"]
    )

    // When
    let data = try encoder.encode(trace)
    let decoded = try decoder.decode(ScanSolanaTrace.self, from: data)

    // Then
    XCTAssertEqual(decoded.from, trace.from)
    XCTAssertEqual(decoded.to, trace.to)
    XCTAssertEqual(decoded.callInput?.type, "transfer")
    XCTAssertEqual(decoded.extraInfo?["key"], "value")
  }
}

// MARK: - ScanSolanaTransferInfo Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaTransferInfo_encodesAndDecodesCorrectly() throws {
    // Given
    let info = ScanSolanaTransferInfo.stub()

    // When
    let data = try encoder.encode(info)
    let decoded = try decoder.decode(ScanSolanaTransferInfo.self, from: data)

    // Then
    XCTAssertEqual(decoded.source, info.source)
    XCTAssertEqual(decoded.destination, info.destination)
    XCTAssertEqual(decoded.lamports, info.lamports)
  }
}

// MARK: - ScanSolanaFuncId (Polymorphic) Codable Tests

extension ScanSolanaCodableTests {
  func test_scanSolanaFuncId_decodesString() throws {
    // Given: funcId as string
    let json = "\"transfer\"".data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanSolanaFuncId.self, from: json)

    // Then
    if case .string(let value) = decoded {
      XCTAssertEqual(value, "transfer")
    } else {
      XCTFail("Expected .string case, got \(decoded)")
    }
  }

  func test_scanSolanaFuncId_decodesBytes() throws {
    // Given: funcId as array of bytes
    let json = "[1, 2, 3, 4]".data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanSolanaFuncId.self, from: json)

    // Then
    if case .bytes(let bytes) = decoded {
      XCTAssertEqual(bytes, [1, 2, 3, 4])
    } else {
      XCTFail("Expected .bytes case, got \(decoded)")
    }
  }

  func test_scanSolanaFuncId_invalidPayloadFallsBackToEmptyString() throws {
    // Given: funcId as an unexpected type (boolean)
    let json = "true".data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanSolanaFuncId.self, from: json)

    // Then
    if case .string(let value) = decoded {
      XCTAssertEqual(value, "")
    } else {
      XCTFail("Expected .string fallback, got \(decoded)")
    }
  }

  func test_scanSolanaFuncId_encodesString() throws {
    // Given
    let funcId = ScanSolanaFuncId.string("transfer")

    // When
    let data = try encoder.encode(funcId)
    let decoded = try decoder.decode(ScanSolanaFuncId.self, from: data)

    // Then
    if case .string(let value) = decoded {
      XCTAssertEqual(value, "transfer")
    } else {
      XCTFail("Expected .string case after round-trip, got \(decoded)")
    }
  }

  func test_scanSolanaFuncId_encodesBytes() throws {
    // Given
    let funcId = ScanSolanaFuncId.bytes([10, 20, 30])

    // When
    let data = try encoder.encode(funcId)
    let decoded = try decoder.decode(ScanSolanaFuncId.self, from: data)

    // Then
    if case .bytes(let bytes) = decoded {
      XCTAssertEqual(bytes, [10, 20, 30])
    } else {
      XCTFail("Expected .bytes case after round-trip, got \(decoded)")
    }
  }

  func test_scanSolanaTrace_decodesFuncIdAsString() throws {
    // Given: trace JSON where funcId is a string
    let json = """
    {
      "from": "0x123",
      "to": "0x456",
      "funcId": "transfer",
      "status": "True"
    }
    """.data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanSolanaTrace.self, from: json)

    // Then
    if case .string(let value)? = decoded.funcId {
      XCTAssertEqual(value, "transfer")
    } else {
      XCTFail("Expected funcId .string, got \(String(describing: decoded.funcId))")
    }
  }

  func test_scanSolanaTrace_decodesFuncIdAsBytes() throws {
    // Given: trace JSON where funcId is a byte array
    let json = """
    {
      "from": "0x123",
      "to": "0x456",
      "funcId": [1, 2, 3, 4],
      "status": "True"
    }
    """.data(using: .utf8)!

    // When
    let decoded = try decoder.decode(ScanSolanaTrace.self, from: json)

    // Then
    if case .bytes(let bytes)? = decoded.funcId {
      XCTAssertEqual(bytes, [1, 2, 3, 4])
    } else {
      XCTFail("Expected funcId .bytes, got \(String(describing: decoded.funcId))")
    }
  }

  func test_scanSolanaTrace_roundTripsWithFuncIdString() throws {
    // Given
    let trace = ScanSolanaTrace.stub(funcId: .string("transfer"))

    // When
    let data = try encoder.encode(trace)
    let decoded = try decoder.decode(ScanSolanaTrace.self, from: data)

    // Then
    if case .string(let value)? = decoded.funcId {
      XCTAssertEqual(value, "transfer")
    } else {
      XCTFail("Expected funcId .string after round-trip, got \(String(describing: decoded.funcId))")
    }
  }

  func test_scanSolanaTrace_roundTripsWithFuncIdBytes() throws {
    // Given
    let trace = ScanSolanaTrace.stub(funcId: .bytes([7, 8, 9]))

    // When
    let data = try encoder.encode(trace)
    let decoded = try decoder.decode(ScanSolanaTrace.self, from: data)

    // Then
    if case .bytes(let bytes)? = decoded.funcId {
      XCTAssertEqual(bytes, [7, 8, 9])
    } else {
      XCTFail("Expected funcId .bytes after round-trip, got \(String(describing: decoded.funcId))")
    }
  }
}

// MARK: - Shapes from connect-api's schema (SDK-305)

extension ScanSolanaCodableTests {
  func test_scanSolanaRiskData_decodesPolicyFields() throws {
    let json = """
    {
      "assessmentId": "assessment-1",
      "assessmentPolicyId": "policy-1",
      "assessmentPolicyName": "Default policy",
      "recommendation": "accept"
    }
    """

    let riskData = try decoder.decode(ScanSolanaRiskData.self, from: Data(json.utf8))

    XCTAssertEqual(riskData.assessmentPolicyId, "policy-1")
    XCTAssertEqual(riskData.assessmentPolicyName, "Default policy")
  }

  func test_scanSolanaTrace_decodesStatusAsBoolNumberOrString() throws {
    func trace(status: String) throws -> ScanSolanaTrace {
      let json = """
      { "from": "a", "to": "b", "funcId": "", "callType": "invoke", "value": 0, "traceAddress": [0], "status": \(status), "extraInfo": { "accounts": ["a", "b"], "computeUnits": 150 } }
      """
      return try decoder.decode(ScanSolanaTrace.self, from: Data(json.utf8))
    }

    let fromBool = try trace(status: "true")
    let fromNumber = try trace(status: "1")
    let fromString = try trace(status: #""True""#)

    XCTAssertEqual(fromBool.status, .bool(true))
    XCTAssertEqual(fromNumber.status, .number(1))
    XCTAssertEqual(fromString.status, .string("True"))
    XCTAssertEqual(fromBool.extraInfo?["computeUnits"]?.value as? Int, 150)
    XCTAssertNotNil(fromBool.extraInfo?["accounts"]?.value as? [Any])
  }

  func test_scanSolanaTrace_decodesValueExactWhenPresent() throws {
    let withExact = """
    { "from": "a", "to": "b", "value": 6716, "valueExact": "6716", "traceAddress": [], "status": "True" }
    """
    let withoutExact = """
    { "from": "a", "to": "b", "value": 6716, "traceAddress": [], "status": "True" }
    """

    let decoded = try decoder.decode(ScanSolanaTrace.self, from: Data(withExact.utf8))
    let reencoded = try decoder.decode(ScanSolanaTrace.self, from: encoder.encode(decoded))

    XCTAssertEqual(decoded.value, 6716)
    XCTAssertEqual(decoded.valueExact, "6716")
    XCTAssertEqual(reencoded.valueExact, "6716")
    XCTAssertNil(try decoder.decode(ScanSolanaTrace.self, from: Data(withoutExact.utf8)).valueExact)
  }

  func test_scanSolanaParsedActionItem_decodesAmountsAboveInt64() throws {
    // A Solana amount is a u64 in base units, so it can be above `Int.max`.
    let json = """
    { "amount": 18446744073.709553, "decimals": 9, "decimalValue": 18446744073709551615, "decimalValueExact": "18446744073709551615" }
    """

    let decoded = try decoder.decode(ScanSolanaParsedActionItem.self, from: Data(json.utf8))
    let reencoded = try decoder.decode(ScanSolanaParsedActionItem.self, from: encoder.encode(decoded))

    XCTAssertEqual(decoded.decimalValue, 1.8446744073709552e19)
    XCTAssertEqual(decoded.decimalValueExact, "18446744073709551615")
    XCTAssertEqual(reencoded.decimalValue, decoded.decimalValue)
    XCTAssertEqual(reencoded.decimalValueExact, decoded.decimalValueExact)
  }

  func test_scanSolanaTraceStatus_reencodesEachShapeToTheSameLiteral() throws {
    for literal in ["true", "false", "1", #""True""#] {
      let decoded = try decoder.decode(ScanSolanaTraceStatus.self, from: Data(literal.utf8))
      XCTAssertEqual(try String(decoding: encoder.encode(decoded), as: UTF8.self), literal)
    }
  }

  func test_scanSolanaTraceStatus_decodesAnUnexpectedShapeWithoutThrowing() throws {
    for literal in ["[1]", #"{"a":1}"#] {
      XCTAssertEqual(try decoder.decode(ScanSolanaTraceStatus.self, from: Data(literal.utf8)), .string(""), literal)
    }
  }
}

// MARK: - Staging capture (SDK-305)

/// A response captured on 2026-12-21 from staging (`api.portalhq.dev`) through connect-api's
/// `/api/v3/clients/me/integrations/hypernative/solana/scan` proxy, for the SPM Example's Solana
/// transaction. It is the whole response body, redacted: assessment, policy and risk-insight ids
/// are placeholders, and lists are cut to their first two items, except `trace`, which keeps all
/// five calls.
extension ScanSolanaCodableTests {
  static let capturedScanSolana = #"""
  {"data":{"rawResponse":{"success":true,"data":{"assessmentId":"00000000-0000-4000-8000-000000000001","assessmentTimestamp":"2026-12-21T18:30:00.375Z","recommendation":"warn","findings":[{"typeId":"F-1929","title":"This transaction may fail onchain","description":"Please check your submitted transaction\u2019s destination, parameters, and gas and submit a corrected one","details":"Reason: MaxLoadedAccountsDataSizeExceeded","severity":"Warn","relatedAssets":[{"chain":"solana","address":"6MWVTis8rmmk6Vt9zmAJJbmb3VuLpzoQ1aHH4N6wQEGh","type":"Contract","involvementTypes":["destination"],"tag":"6MWVTis8rmmk6Vt9zmAJJbmb3VuLpzoQ1aHH4N6wQEGh"},{"chain":"solana","address":"cTVLoQdWzfgCArmDYh94fDjAVA6DcCgEf53y3dUzTbP","type":"Wallet","involvementTypes":["origin"],"tag":"cTVLoQdWzfgCArmDYh94fDjAVA6DcCgEf53y3dUzTbP"}]}],"balanceChanges":{"96gYZGLnJYVFmbjzopPSU6QiEV5fGqZNyN9nmNhvrZU5":[{"changeType":"receive","tokenSymbol":"SOL","usdValue":"0.0003848267948760986328125","amount":"0.000006716","chain":"solana","decimals":9,"nonScaledAmount":6716,"originalValue":"6716","nonScaledAmountExact":"6716"}],"cTVLoQdWzfgCArmDYh94fDjAVA6DcCgEf53y3dUzTbP":[{"changeType":"send","tokenSymbol":"SOL","usdValue":"-0.0003848267948760986328125","amount":"0.000006716","chain":"solana","decimals":9,"nonScaledAmount":6716,"originalValue":"6716","nonScaledAmountExact":"6716"}]},"parsedActions":{"ethValues":[{"amountInUsd":0.00038482679487609865,"amount":6.716e-06,"from":"cTVLoQdWzfgCArmDYh94fDjAVA6DcCgEf53y3dUzTbP","to":"96gYZGLnJYVFmbjzopPSU6QiEV5fGqZNyN9nmNhvrZU5","decimals":9,"decimalValue":6716,"callIndex":3,"price":57.29999923706055,"priceSource":"COINGECKO","decimalValueExact":"6716"}]},"blockNumber":484301074,"trace":[{"from":"cTVLoQdWzfgCArmDYh94fDjAVA6DcCgEf53y3dUzTbP","to":"ComputeBudget111111111111111111111111111111","funcId":[2,192,69,4,0],"callType":"call","value":0,"valueExact":"0","traceAddress":[0],"status":"True","callInput":{"type":"unknown","info":"K17Tvf"},"extraInfo":{}},{"from":"cTVLoQdWzfgCArmDYh94fDjAVA6DcCgEf53y3dUzTbP","to":"ComputeBudget111111111111111111111111111111","funcId":[3,6,0,0,0,0,0,0,0],"callType":"call","value":0,"valueExact":"0","traceAddress":[1],"status":"True","callInput":{"type":"unknown","info":"3ETmdmnnme5M"},"extraInfo":{}},{"from":"cTVLoQdWzfgCArmDYh94fDjAVA6DcCgEf53y3dUzTbP","to":"6MWVTis8rmmk6Vt9zmAJJbmb3VuLpzoQ1aHH4N6wQEGh","funcId":[10,15,9,1,7,7,6,6,1,0,0,0,3,1,240,10,6,1,19,21,27,6,2,2,0,0,15,3,2,0,0,6,1,33,35,40,17,4,1,25,0,15,3,2,0,0,6,1,46,48,54,15,3,2,0,0,6,2,2,0,0,0,8,6,6,8,8,0,3,1,9,6,9,5,5,6,0,2,5,0,4,7,1,0,0],"callType":"call","value":0,"valueExact":"0","traceAddress":[2],"status":"True","callInput":{"type":"unknown","info":"4Ach65TXVGmps5uwvxfjErodY15s2DCHYJHyPMZAGizgDfWVitmNAaMJDbUG6eMr77KvpMRewfXRZi7xrjD5oqrQvJXJvuRTogsLfZbsMKjB4v2Uchbd"},"extraInfo":{}},{"from":"cTVLoQdWzfgCArmDYh94fDjAVA6DcCgEf53y3dUzTbP","to":"11111111111111111111111111111111","funcId":"transfer","callType":"call","value":0,"valueExact":"0","traceAddress":[3],"status":"True","callInput":{"type":"transfer","info":{"source":"cTVLoQdWzfgCArmDYh94fDjAVA6DcCgEf53y3dUzTbP","destination":"96gYZGLnJYVFmbjzopPSU6QiEV5fGqZNyN9nmNhvrZU5","lamports":6716}},"extraInfo":{}},{"from":"cTVLoQdWzfgCArmDYh94fDjAVA6DcCgEf53y3dUzTbP","to":"ComputeBudget111111111111111111111111111111","funcId":[4,96,204,5,0],"callType":"call","value":0,"valueExact":"0","traceAddress":[4],"status":"True","callInput":{"type":"unknown","info":"VedfFD"},"extraInfo":{}}],"riIds":["REDACTED_riId"],"assessmentPolicyId":"00000000-0000-4000-8000-000000000003","assessmentPolicyName":"Default Policy","interpretationSummary":"Interact with Arbitrage Bot (6MWVT) (simulation failed)"},"error":null,"version":"2.78.0-patch.5+e497813d8","service":"@hypernative/server"}}}
  """#

  func test_capturedScanSolana_decodes() throws {
    let riskData = try XCTUnwrap(decoder.decode(ScanSolanaResponse.self, from: Data(Self.capturedScanSolana.utf8)).data?.rawResponse.data)

    XCTAssertEqual(riskData.recommendation, "warn")
    XCTAssertEqual(riskData.assessmentPolicyId, "00000000-0000-4000-8000-000000000003")
    XCTAssertEqual(riskData.assessmentPolicyName, "Default Policy")
    XCTAssertEqual(riskData.balanceChanges?.count, 2)
    let transfer = try XCTUnwrap(riskData.parsedActions?.ethValues?.first)
    XCTAssertEqual(transfer.decimalValue, 6716)
    XCTAssertEqual(transfer.decimalValueExact, "6716")
    let traces = try XCTUnwrap(riskData.trace)
    XCTAssertEqual(traces.count, 5)
    XCTAssertEqual(traces.map(\.status), Array(repeating: .string("True"), count: 5))
    XCTAssertEqual(traces.map(\.valueExact), Array(repeating: "0", count: 5))
    XCTAssertEqual(traces[0].extraInfo?.isEmpty, true)
    guard case .bytes = traces[0].funcId else { return XCTFail("Expected byte funcId, got \(String(describing: traces[0].funcId))") }
    guard case .string("transfer") = traces[3].funcId else { return XCTFail("Expected \"transfer\", got \(String(describing: traces[3].funcId))") }
    guard case .transfer = traces[3].callInput?.info else { return XCTFail("Expected transfer info, got \(String(describing: traces[3].callInput?.info))") }
  }
}
