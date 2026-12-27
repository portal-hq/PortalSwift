//
//  ResultTreeTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

final class ResultTreeTests: XCTestCase {
  func testReadsAnSDKTypeThatCanOnlyBeDecoded() throws {
    let json = """
    { "nativeBalance": { "balance": "0.42", "decimals": 18, "name": "Monad", "symbol": "MON" }, "tokenBalances": [], "nfts": null }
    """
    let tree = try ResultTree(JSONDecoder().decode(AssetsResponse.self, from: Data(json.utf8)))

    XCTAssertEqual(tree["nativeBalance.balance"], .text("0.42"))
    XCTAssertEqual(tree["nativeBalance.decimals"], .number("18"))
    XCTAssertEqual(tree["tokenBalances"], .list([]))
    XCTAssertEqual(tree["nfts"], .null)
    XCTAssertNil(tree["nativeBalance.nothing"])
  }

  func testReadsPlainValues() {
    XCTAssertEqual(ResultTree(true), .bool(true))
    XCTAssertEqual(ResultTree(1), .number("1"))
    XCTAssertEqual(ResultTree(0.1), .number("0.1"))
    XCTAssertEqual(ResultTree(Optional("text") as Any), .text("text"))
    XCTAssertEqual(ResultTree(PortalNamespace.eip155), .text("eip155"))
    XCTAssertEqual(ResultTree(Data([0xDE, 0xAD])), .text("0xdead"))
    XCTAssertEqual(ResultTree(["b": 2, "a": 1]), .object([.init(name: "a", value: .number("1")), .init(name: "b", value: .number("2"))]))
  }

  func testReadsTheSDKsAddressMap() {
    let addresses: [PortalNamespace: String?] = [.eip155: "0xabc", .solana: nil]
    let tree = ResultTree(addresses)
    XCTAssertEqual(tree["eip155"], .text("0xabc"))
    XCTAssertEqual(tree["solana"], .null)
  }

  func testReadsEnumsWithValuesAndTuples() {
    enum Shape { case circle(radius: Int), point }
    XCTAssertEqual(ResultTree(Shape.point), .text("point"))
    XCTAssertEqual(ResultTree(Shape.circle(radius: 2))["circle.radius"], .number("2"))
    XCTAssertEqual(ResultTree((ethereum: "0x1", solana: "S"))["ethereum"], .text("0x1"))
  }

  func testAListFitsOnOneLine() {
    XCTAssertEqual(ResultTree(["a", "b"]).shortText, "a, b")
    XCTAssertEqual(ResultTree([String]()).shortText, "None")
    XCTAssertEqual(ResultTree(1).shortText, "1")
  }

  func testAnObjectThatPointsAtItselfEnds() {
    final class Node { var next: Node? }
    let node = Node()
    node.next = node
    XCTAssertFalse(ResultTree(node).json.isEmpty)
    node.next = nil
  }

  func testJSONIsValid() throws {
    let tree = ResultTree(["text": "a \"quoted\"\nline", "list": [1, 2], "none": NSNull(), "empty": [String]()] as [String: Any])
    let parsed = try JSONSerialization.jsonObject(with: Data(tree.json.utf8)) as? [String: Any]
    XCTAssertEqual(parsed?["text"] as? String, "a \"quoted\"\nline")
    XCTAssertEqual(parsed?["list"] as? [Int], [1, 2])
  }
}
