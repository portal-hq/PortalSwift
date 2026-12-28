//
//  ChecksTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

final class ChecksTests: XCTestCase {
  private let result = ResultTree(["hash": "0xab", "items": [String](), "count": 3, "same": "0xAB", "sol": "Ab", "solOther": "aB", "none": ""] as [String: Any])

  private func evaluate(_ json: String) throws -> Bool {
    try JSONDecoder().decode(CheckSpec.self, from: Data(json.utf8)).evaluate(result).passed
  }

  func testEachTypePassesAndFails() throws {
    XCTAssertTrue(try evaluate(#"{ "type": "notEmpty", "path": "hash" }"#))
    XCTAssertFalse(try evaluate(#"{ "type": "notEmpty", "path": "items" }"#))
    XCTAssertTrue(try evaluate(#"{ "type": "equals", "path": "count", "value": "3" }"#))
    XCTAssertFalse(try evaluate(#"{ "type": "equals", "path": "count", "value": "4" }"#))
    XCTAssertTrue(try evaluate(#"{ "type": "matches", "path": "hash", "value": "^0x[0-9a-f]+$" }"#))
    XCTAssertFalse(try evaluate(#"{ "type": "matches", "path": "hash", "value": "^z" }"#))
    XCTAssertTrue(try evaluate(#"{ "type": "contains", "path": "hash", "value": "ab" }"#))
    XCTAssertFalse(try evaluate(#"{ "type": "contains", "path": "hash", "value": "ff" }"#))
  }

  func testARunWithoutDataIsNotAPass() {
    XCTAssertTrue(try evaluate(#"{ "type": "hasData", "path": "hash" }"#))
    XCTAssertThrowsError(try evaluate(#"{ "type": "hasData", "path": "items" }"#)) { XCTAssertTrue($0 is NoDataToCheck) }
  }

  func testSameAddressIgnoresCaseOnlyOnEVM() throws {
    XCTAssertTrue(try evaluate(#"{ "type": "sameAddress", "path": "hash", "value": "same" }"#))
    XCTAssertFalse(try evaluate(#"{ "type": "sameAddress", "path": "hash", "value": "sol" }"#))
    XCTAssertFalse(try evaluate(#"{ "type": "sameAddress", "path": "sol", "value": "solOther" }"#))
    XCTAssertFalse(try evaluate(#"{ "type": "sameAddress", "path": "none", "value": "none" }"#), "Two missing addresses aren't the same one")
    XCTAssertThrowsError(try evaluate(#"{ "type": "sameAddress", "path": "hash", "value": "nothing" }"#))
  }

  func testAPathCanDifferPerPlatform() throws {
    XCTAssertTrue(try evaluate(#"{ "type": "notEmpty", "path": { "ios": "hash", "android": "txHash" } }"#))
  }

  func testAMistakeInTheCatalogIsAnError() {
    XCTAssertThrowsError(try evaluate(#"{ "type": "isNice", "path": "hash" }"#)) { XCTAssertTrue($0 is InvalidCheck) }
    XCTAssertThrowsError(try evaluate(#"{ "type": "notEmpty", "path": "nothing" }"#)) { XCTAssertTrue($0 is InvalidCheck) }
    XCTAssertThrowsError(try evaluate(#"{ "type": "equals", "path": "hash" }"#)) { XCTAssertTrue($0 is InvalidCheck) }
  }
}
