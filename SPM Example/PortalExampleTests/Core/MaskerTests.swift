//
//  MaskerTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

final class MaskerTests: XCTestCase {
  private let masker = Masker()

  func testHidesCredentialsByTheirName() {
    let texts = [
      "Authorization: Bearer top-secret-value",
      "authorization=Basic top-secret-value",
      #"{"Authorization":"Bearer top-secret-value"}"#,
      #"{"clientApiKey":"top-secret-value","clientId":"visible"}"#,
      #"{\"password\":\"top-secret-value\"}"#,
      "x-api-key: top-secret-value",
      #"{"share": "top-secret-value"}"#,
      "privateKey=top-secret-value"
    ]
    for text in texts {
      let masked = masker.mask(text)
      XCTAssertFalse(masked.hidden.contains("top-secret-value"), masked.hidden)
      XCTAssertEqual(masked.text(showingSensitive: true), text)
    }
  }

  func testHidesAKnownSecretAnywhere() {
    masker.add(secret: "hunter2-long")
    XCTAssertEqual(masker.mask("got hunter2-long back").hidden, "got •••••••• back")
  }

  /// The fields of a share have names like `n` and `p`, so its numbers are found by their length.
  func testHidesTheNumbersOfAShare() {
    let number = String(repeating: "7", count: 77)
    XCTAssertEqual(masker.mask(#"{"Rank":0,"n":"\#(number)","p":\#(number)}"#).hidden, #"{"Rank":0,"n":"••••••••","p":••••••••}"#)
    XCTAssertEqual(masker.mask("1000000000000000000 wei").hidden, "1000000000000000000 wei")
  }

  func testHidesACipherTextWithoutItsName() {
    let cipherText = String(repeating: "aB3/", count: 2000)
    XCTAssertEqual(masker.mask("stored \(cipherText) at last").hidden, "stored •••••••• at last")
  }

  func testLeavesEverythingElse() {
    let texts = [
      "0x9c2f6a1b3e5d7c8f0a2b4c6d8e0f1a3b5c7d41be on eip155:10143",
      #"{"backupSharePairId":"abc","tokenAddress":"0x1","sharePrice":"2"}"#,
      #"{"email":null,"password" : null }"#, #"{"secret":{"id":"1"},"share":[]}"#,
      // The data of a contract call, which can be mostly zeros.
      "0x51945447" + String(repeating: "0", count: 128) + " and " + String(repeating: "0", count: 70) + "ff"
    ]
    for text in texts {
      XCTAssertEqual(masker.mask(text).hidden, text)
    }
  }

  /// `token` names a credential in one API and an asset in another.
  func testTellsAnAssetFromACredential() {
    let assets = [
      #"{"token":"USDC","amount":"1"}"#, #"{"token":"0x9c2f6a1b3e5d7c8f0a2b4c6d8e0f1a3b5c7d41be"}"#, "token=USDC",
      #"{"token":{"symbol":"USDC"}}"#, #"{ "token" : [ { "symbol": "USDC" } ] }"#
    ]
    for text in assets {
      XCTAssertEqual(masker.mask(text).hidden, text)
    }
    let credentials = [#"{"token":"Made0Up1Token2For3Tests-Ab4Cd5Ef6"}"#, #"{"token":{"accessToken":"Made0Up1"}}"#, "auth?token=Made0Up1Token2For3Tests-Ab4Cd5Ef6", #"{"token":"USDC-but-longer"}"#]
    for text in credentials {
      XCTAssertTrue(masker.mask(text).hidden.contains(MaskedText.dots), text)
    }
  }

  func testSavingLeavesTheValuesOutAndTheyCanBePutBack() throws {
    for text in ["password=hunter2-long", "a password=one-value, then secret=another-value end", "nothing here"] {
      let masked = masker.mask(text)
      let saved = try JSONEncoder().encode(masked)
      XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("value"))
      let loaded = try JSONDecoder().decode(MaskedText.self, from: saved)
      XCTAssertEqual(loaded.restoring(masked.sensitiveValues), masked)
    }
  }

  func testAVeryLongTextIsCutWithoutLosingItsMarks() {
    let text = masker.mask("password=" + String(repeating: "x", count: 50))
    let short = text.shortened(to: 20)
    XCTAssertEqual(short.hidden, "password=••••••••… (59 characters)")
    XCTAssertEqual(text.shortened(to: 59), text)
  }

  func testIgnoresAVeryShortSecret() {
    masker.add(secret: "a")
    XCTAssertEqual(masker.mask("banana").hidden, "banana")
  }
}
