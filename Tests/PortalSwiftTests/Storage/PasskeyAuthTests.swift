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
  private var logger = RecordingLogger()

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

/// Records the options each sign-in was started with, then answers like `MockPasskeyAuth`.
@available(iOS 16, *)
private final class OptionsRecordingPasskeyAuth: MockPasskeyAuth {
  private(set) var signInOptions: [AuthenticationOptions] = []

  override func signInWith(_ options: AuthenticationOptions, preferImmediatelyAvailableCredentials: Bool) {
    self.signInOptions.append(options)
    super.signInWith(options, preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials)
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

// MARK: - PasskeyStorage sign-in options

// These check that `PasskeyStorage` hands the server's `begin-login` options to `signInWith` on
// both paths, and that the request built from them allows the server's passkeys. `signInWith`
// itself is replaced by the double, so they don't cover its call to `makeAssertionRequest`.
@available(iOS 16, *)
@MainActor
extension PasskeyAuthTests {
  /// A storage whose transport answers with `responses` in order, with an anchor set so the
  /// passkey prompt starts.
  private func makeStorage(auth: PasskeyAuth, responses: [Data]) -> PasskeyStorage {
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = responses
    let storage = PasskeyStorage(auth: auth, encryption: MockPortalEncryption(), requests: spy)
    storage.credentials = MockCredentials(tokenValue: "pk-tok-1")
    storage.anchor = MockAuthenticationAnchor()
    return storage
  }

  private func encodedServerOptions() throws -> Data {
    let options = Self.authenticationOptions(allowCredentialIds: [
      Self.firstCredentialId.toBase64Url(),
      Self.secondCredentialId.toBase64Url()
    ])
    return try JSONEncoder().encode(WebAuthnAuthenticationOption(options: options, sessionId: "test-session-id"))
  }

  /// The credential IDs the sign-in request built from the options `auth` received would allow.
  private func allowedCredentialIds(
    signedInWith auth: OptionsRecordingPasskeyAuth,
    file: StaticString = #filePath,
    line: UInt = #line
  ) throws -> [Data] {
    XCTAssertEqual(auth.signInOptions.count, 1, file: file, line: line)
    let options = try XCTUnwrap(auth.signInOptions.first, file: file, line: line)
    return auth.makeAssertionRequest(options).allowedCredentials.map(\.credentialID)
  }

  func test_read_passesTheServersSignInOptionsToPasskeyAuth() async throws {
    // given
    let auth = OptionsRecordingPasskeyAuth()
    let storage = try makeStorage(auth: auth, responses: [
      encodedServerOptions(),
      JSONEncoder().encode(MockConstants.mockPasskeyReadResponse)
    ])
    defer { storage.anchor = nil }

    // when
    let key = try await withTimeout { try await storage.read() }

    // then
    XCTAssertEqual(key, MockConstants.mockEncryptionKey)
    XCTAssertEqual(try allowedCredentialIds(signedInWith: auth), [Self.firstCredentialId, Self.secondCredentialId])
  }

  func test_write_passesTheServersSignInOptionsToPasskeyAuth_whenAPasskeyIsRegistered() async throws {
    // given
    let auth = OptionsRecordingPasskeyAuth()
    let storage = try makeStorage(auth: auth, responses: [
      JSONEncoder().encode(PasskeyStatusResponse(status: .RegisteredWithCredential)),
      encodedServerOptions(),
      Data()
    ])
    defer { storage.anchor = nil }

    // when
    let didWrite = try await withTimeout { try await storage.write(MockConstants.mockEncryptionKey) }

    // then
    XCTAssertEqual(didWrite, true)
    XCTAssertEqual(try allowedCredentialIds(signedInWith: auth), [Self.firstCredentialId, Self.secondCredentialId])
  }
}
