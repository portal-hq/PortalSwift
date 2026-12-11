//
//  PasskeyAuthTests.swift
//  PortalSwiftTests
//
//  Created by Portal Labs, Inc.
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

import AuthenticationServices
@testable import PortalSwift
import XCTest

/// How the passkey sign-in request is built from the server's `begin-login` options.
@available(iOS 16, *)
final class PasskeyAuthTests: XCTestCase {
  private var logger: RecordingLogger!

  override func setUp() {
    super.setUp()
    self.logger = RecordingLogger()
    self.logger.install()
  }

  override func tearDown() {
    self.logger.uninstall()
    super.tearDown()
  }

  static let challenge = Data("passkey-auth-tests-challenge".utf8)
  /// Encodes to `-_-_AQ`, so decoding has to map both base64url characters back.
  static let firstCredentialId = Data([0xFB, 0xFF, 0xBF, 0x01])
  static let secondCredentialId = Data(repeating: 0x2A, count: 16)

  static func authenticationOptions(allowCredentialIds ids: [String?]) -> AuthenticationOptions {
    AuthenticationOptions(
      publicKey: AuthenticationOptions.PublicKey(
        challenge: challenge.toBase64Url(),
        timeout: 60000,
        rpId: "portalhq.io",
        allowCredentials: ids.map { AuthenticationOptions.Credential(type: "public-key", id: $0) },
        userVerification: "preferred"
      )
    )
  }

  /// The warnings `PasskeyAuth` logged.
  var passkeyAuthWarnings: [String] {
    self.logger.messages(at: .warn).filter { $0.hasPrefix("[PasskeyAuth]") }
  }
}

// MARK: - makeAssertionRequest

// `PasskeyAuth` is main actor-isolated: it conforms to the AuthenticationServices protocols, which
// the iOS 26 SDK marks `@MainActor`.
@available(iOS 16, *)
@MainActor
extension PasskeyAuthTests {
  func test_makeAssertionRequest_allowsOnlyTheListedPasskeys() {
    // given: a domain other than the options' `rpId`, so the request has to take it from `auth`
    let auth = PasskeyAuth(domain: "example.test")
    let options = Self.authenticationOptions(allowCredentialIds: [
      Self.firstCredentialId.toBase64Url(),
      Self.secondCredentialId.toBase64Url()
    ])

    // when
    let request = auth.makeAssertionRequest(options)

    // then
    XCTAssertEqual(request.allowedCredentials.map(\.credentialID), [Self.firstCredentialId, Self.secondCredentialId])
    XCTAssertEqual(request.challenge, Self.challenge)
    XCTAssertEqual(request.relyingPartyIdentifier, "example.test")
    XCTAssertEqual(passkeyAuthWarnings, [])
  }

  func test_makeAssertionRequest_allowsAnyPasskey_andWarns_whenTheListIsEmpty() {
    // given
    let auth = PasskeyAuth()

    // when
    let request = auth.makeAssertionRequest(Self.authenticationOptions(allowCredentialIds: []))

    // then
    XCTAssertTrue(request.allowedCredentials.isEmpty)
    XCTAssertEqual(request.challenge, Self.challenge)
    XCTAssertEqual(passkeyAuthWarnings.count, 1)
    XCTAssertTrue(passkeyAuthWarnings.first?.contains("listed no passkeys") ?? false, "\(passkeyAuthWarnings)")
  }

  func test_makeAssertionRequest_allowsAnyPasskey_andWarns_whenNoIdCanBeDecoded() {
    // given: a missing ID, an empty one, and two that aren't base64url
    let auth = PasskeyAuth()
    let options = Self.authenticationOptions(allowCredentialIds: [nil, "", "not base64url!", "abcde"])

    // when
    let request = auth.makeAssertionRequest(options)

    // then
    XCTAssertTrue(request.allowedCredentials.isEmpty)
    XCTAssertEqual(passkeyAuthWarnings.count, 1)
    XCTAssertTrue(passkeyAuthWarnings.first?.contains("None of the 4 passkey IDs") ?? false, "\(passkeyAuthWarnings)")
  }

  func test_makeAssertionRequest_skipsIdsThatCantBeDecoded_andWarns() {
    // given
    let auth = PasskeyAuth()
    let options = Self.authenticationOptions(allowCredentialIds: [nil, Self.secondCredentialId.toBase64Url(), "!!"])

    // when
    let request = auth.makeAssertionRequest(options)

    // then
    XCTAssertEqual(request.allowedCredentials.map(\.credentialID), [Self.secondCredentialId])
    XCTAssertEqual(passkeyAuthWarnings.count, 1)
    XCTAssertTrue(passkeyAuthWarnings.first?.contains("Skipped 2 of the 3 passkey IDs") ?? false, "\(passkeyAuthWarnings)")
  }
}
