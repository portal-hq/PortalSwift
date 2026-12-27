//
//  TypedMessageTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

final class TypedMessageTests: XCTestCase {
  func testTheHashFollowsEIP712() async throws {
    var hashed: [Data] = []
    let message = TypedMessage(contents: "Hi", chainNumber: 10143)
    // Answers with 32 bytes that say which call this was, so every part can be told apart.
    let hash = try await message.hash { data in
      hashed.append(data)
      return Data(repeating: UInt8(hashed.count), count: 32)
    }
    func part(_ call: UInt8) -> Data { Data(repeating: call, count: 32) }

    XCTAssertEqual(hashed.count, 7)
    XCTAssertEqual(hashed[0], Data("EIP712Domain(string name,uint256 chainId)".utf8))
    XCTAssertEqual(hashed[2], Data("Mail(string contents)".utf8))
    XCTAssertEqual(hashed[4], part(1) + part(2) + Data(count: 30) + [0x27, 0x9F])
    XCTAssertEqual(hashed[5], part(3) + part(4))
    XCTAssertEqual(hashed[6], Data([0x19, 0x01]) + part(5) + part(6))
    XCTAssertEqual(hash, part(7))
  }

  func testAnyTextStaysValidJSON() throws {
    let json = try TypedMessage(contents: #"Say "hi" \ é"#, chainNumber: 1).json()
    let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    XCTAssertEqual((object?["message"] as? [String: String])?["contents"], #"Say "hi" \ é"#)
    XCTAssertEqual((object?["domain"] as? [String: String])?["chainId"], "1")
  }

  func testHexIsReadWithAndWithoutItsPrefix() throws {
    XCTAssertEqual(try Data(hexText: "0x0aff"), Data([10, 255]))
    XCTAssertEqual(try Data(hexText: "0AFF"), Data([10, 255]))
    XCTAssertEqual(try Data(hexText: "0x"), Data())
    for wrong in ["0x0", "xyz1", "0x0g"] {
      XCTAssertThrowsError(try Data(hexText: wrong), wrong)
    }
  }
}
