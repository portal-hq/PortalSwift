//
//  PasskeyStorageTests.swift
//
//
//  Created by Blake Williams on 3/31/24.
//

import AuthenticationServices
@testable import PortalSwift
import XCTest

// TODO: - To test the integration with `PasskeyAuth`, but we need to refactor some code for that to not expose more public functions.
// TODO: - To test the integration with `PortalRequests`, in order to do that we need to refactor the functions to be each function doing only one thing and to enable controlling the functions that depends on the `sessionId`

@available(iOS 16, *)
final class PasskeyStorageTests: XCTestCase {
  var storage: PasskeyStorage?

  /// The passkey ceremony double the credentials cases build the storage with, so a case can
  /// prove that a local credential failure short-circuits *before* the user is ever prompted.
  var passkeyAuth: RecordingPasskeyAuth?

  /// Captures every line the SDK logs, so the security cases can prove the bearer is never
  /// written to a log.
  var recordingLogger: RecordingLogger?

  override func setUpWithError() throws {
    // The registry's once-ever "reported" flags are process-wide; without this reset a credential
    // reported by an earlier case could silently suppress the report a later case asserts on.
    CredentialInvalidationRegistry.shared.resetForTesting()
    let logger = RecordingLogger()
    logger.install()
    recordingLogger = logger
    initPasskeyStorage()
  }

  override func tearDownWithError() throws {
    storage = nil
    passkeyAuth = nil
    recordingLogger?.uninstall()
    recordingLogger = nil
    CredentialInvalidationRegistry.shared.resetForTesting()
  }
}

// MARK: - Credentials test doubles

/// `MockPasskeyAuth` that also counts the ceremonies it was asked to start, and records the
/// options each sign-in was started with.
///
/// The credential cases need more than "no request was sent": a token that cannot be resolved must
/// stop the operation before the system passkey sheet is presented, and the only way to observe
/// that is to count `signInWith`/`signUpWith`. Lock-guarded because the storage starts ceremonies
/// from the main queue while the test asserts from its own.
@available(iOS 16, *)
final class RecordingPasskeyAuth: MockPasskeyAuth {
  private let lock = NSLock()
  private var _signInOptions: [AuthenticationOptions] = []
  private var _signUpCalls = 0

  /// The options each authentication ceremony was started with, in order.
  var signInOptions: [AuthenticationOptions] {
    self.lock.lock()
    defer { self.lock.unlock() }
    return self._signInOptions
  }

  /// How many authentication ceremonies were started.
  var signInCalls: Int {
    self.signInOptions.count
  }

  /// How many registration ceremonies were started.
  var signUpCalls: Int {
    self.lock.lock()
    defer { self.lock.unlock() }
    return self._signUpCalls
  }

  /// Ceremonies of either kind, which is what the "nothing user-facing happened" cases assert on.
  var ceremonyCalls: Int {
    self.signInCalls + self.signUpCalls
  }

  override func signInWith(_ options: AuthenticationOptions, preferImmediatelyAvailableCredentials: Bool) {
    self.lock.lock()
    self._signInOptions.append(options)
    self.lock.unlock()
    super.signInWith(options, preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials)
  }

  override func signUpWith(_ options: RegistrationOptions) {
    self.lock.lock()
    self._signUpCalls += 1
    self.lock.unlock()
    super.signUpWith(options)
  }
}

/// A counter a preset transport hook bumps, so a case can prove the hook it installed itself is
/// the one that still runs after the storage was given a credential.
final class PasskeyCallMarker {
  private let lock = NSLock()
  private var _count = 0

  /// How many times the marker closure ran.
  var count: Int {
    self.lock.lock()
    defer { self.lock.unlock() }
    return self._count
  }

  /// Records one invocation.
  func fire() {
    self.lock.lock()
    self._count += 1
    self.lock.unlock()
  }
}

/// The error a failing host credential provider throws, with a description that deliberately
/// carries no token so the "never leaks a secret" cases cannot pass by accident.
enum PasskeyCredentialProviderError: LocalizedError {
  case boom

  var errorDescription: String? {
    "The host credential provider failed."
  }
}

// MARK: - Test Helpers

@available(iOS 16, *)
extension PasskeyStorageTests {
  func initPasskeyStorage(
    requests: PortalRequestsProtocol? = nil
  ) {
    let portalRequests = requests ?? MockPortalRequests()
    storage = PasskeyStorage(auth: MockPasskeyAuth(), encryption: MockPortalEncryption(), requests: portalRequests)
    storage?.apiKey = MockConstants.mockApiKey
    storage?.api = PortalApi(apiKey: MockConstants.mockApiKey, requests: MockPortalRequests())
    // Runs before any passkey operation a case starts afterwards: the main queue runs blocks in
    // the order they were queued, and `read()`, `write()` and `validateOperations()` check the
    // anchor on the main actor, which runs on that queue.
    DispatchQueue.main.async {
      self.storage?.anchor = MockAuthenticationAnchor()
    }
  }
}

// MARK: - decrypt  tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func testDecrypt() async throws {
    let expectation = XCTestExpectation(description: "PasswordStorage.write(value)")
    let mockGenerateResponse = try MockConstants.mockGenerateResponse
    let decryptResult = try await storage?.decrypt(MockConstants.mockCiphertext, withKey: MockConstants.mockEncryptionKey)
    guard let decryptedData = decryptResult?.data(using: .utf8) else {
      throw PasswordStorageError.unableToEncodeData
    }
    let generateResponse = try JSONDecoder().decode(PortalMpcGenerateResponse.self, from: decryptedData)
    XCTAssertEqual(generateResponse["ED25519"]?.id, mockGenerateResponse["ED25519"]?.id)
    XCTAssertEqual(generateResponse["SECP256K1"]?.id, mockGenerateResponse["SECP256K1"]?.id)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }
}

// MARK: - encrypt tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func testEncrypt() async throws {
    let expectation = XCTestExpectation(description: "PasswordStorage.write(value)")
    let shareData = try JSONEncoder().encode(MockConstants.mockWalletSigningShare)
    guard let shareString = String(data: shareData, encoding: .utf8) else {
      throw PasswordStorageError.unableToEncodeData
    }
    let encryptedData = try await storage?.encrypt(shareString)
    XCTAssertEqual(encryptedData, MockConstants.mockEncryptData)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }
}

// MARK: - read tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func testRead() async throws {
    let expectation = XCTestExpectation(description: "PasskeyStorage.write(value)")
    let result = try await storage?.read()
    XCTAssertEqual(result, MockConstants.mockEncryptionKey)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func test_read_willCall_executeRequest_twice() async throws {
    // given
    let portalRequestsSpy = MockPortalRequests()
    initPasskeyStorage(requests: portalRequestsSpy)

    // and given
    _ = try await storage?.read()

    let executeCallsCount = await portalRequestsSpy.executeCallsCount

    // then
    XCTAssertEqual(executeCallsCount, 2)
  }
}

// MARK: - write tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func testWrite() async throws {
    let expectation = XCTestExpectation(description: "PasskeyStorage.write(value)")
    let success = try await storage?.write(MockConstants.mockEncryptionKey) ?? false
    XCTAssertTrue(success)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func test_write_willCall_executeRequest_onlyOnce() async throws {
    // given
    let portalRequestsSpy = MockPortalRequests()
    initPasskeyStorage(requests: portalRequestsSpy)

    // and given
    _ = try await storage?.write("")

    let getCallsCount = await portalRequestsSpy.getCallsCount
    let executeCallsCount = await portalRequestsSpy.executeCallsCount

    // then
    XCTAssertEqual(executeCallsCount, 3)
    XCTAssertEqual(getCallsCount, 1)
  }
}

// MARK: - delete tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_delete_willThrowCorrectError() async throws {
    do {
      // given
      _ = try await storage?.delete()
      XCTFail("Expected error not thrown when calling PasskeyStorage.delete().")
    } catch {
      XCTAssertEqual(error as? StorageError, StorageError.mustExtendStorageClass)
    }
  }
}

// MARK: - validateOperations tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_validateOperation_willReturnTrue_whenAnchorIsSet() async throws {
    // given
    let isValid = try await storage?.validateOperations() ?? false

    // then
    XCTAssertTrue(isValid)
  }
}

// MARK: - beginLogin tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_beginLogin_willCall_executeRequest_onlyOnce() async throws {
    // given
    let portalRequestsSpy = PortalRequestsSpy()
    portalRequestsSpy.returnData = try JSONEncoder().encode(MockConstants.mockPasskeyAuthenticationOptions)
    initPasskeyStorage(requests: portalRequestsSpy)

    // and given
    _ = try await storage?.beginLogin()

    // then
    XCTAssertEqual(portalRequestsSpy.executeCallsCount, 1)
  }

  func test_beginLogin_willCall_executeRequest_passingCorrectUrlPathAndPayloadAndMethod() async throws {
    // given
    let portalRequestsSpy = PortalRequestsSpy()
    portalRequestsSpy.returnData = try JSONEncoder().encode(MockConstants.mockPasskeyAuthenticationOptions)
    initPasskeyStorage(requests: portalRequestsSpy)

    // and given
    _ = try await storage?.beginLogin()

    // then
    XCTAssertEqual(portalRequestsSpy.executeRequestParam?.method, .post)
    XCTAssertEqual(portalRequestsSpy.executeRequestParam?.url.path(), "/passkeys/begin-login")
    XCTAssertEqual(portalRequestsSpy.executeRequestParam?.payload as? [String: String], ["relyingParty": "portalhq.io"])
  }
}

// MARK: - beginRegistration tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_beginRegistration_willCall_executeRequest_onlyOnce() async throws {
    // given
    let portalRequestsSpy = PortalRequestsSpy()
    portalRequestsSpy.returnData = try JSONEncoder().encode(MockConstants.mockPasskeyRegistrationOptions)
    initPasskeyStorage(requests: portalRequestsSpy)

    // and given
    _ = try await storage?.beginRegistration()

    // then
    XCTAssertEqual(portalRequestsSpy.executeCallsCount, 1)
  }

  func test_beginRegistration_willCall_executeRequest_passingCorrectUrlPathAndPayloadAndMethod() async throws {
    // given
    let portalRequestsSpy = PortalRequestsSpy()
    portalRequestsSpy.returnData = try JSONEncoder().encode(MockConstants.mockPasskeyRegistrationOptions)
    initPasskeyStorage(requests: portalRequestsSpy)

    // and given
    _ = try await storage?.beginRegistration()

    // then
    XCTAssertEqual(portalRequestsSpy.executeRequestParam?.method, .post)
    XCTAssertEqual(portalRequestsSpy.executeRequestParam?.url.path(), "/passkeys/begin-registration")
    XCTAssertEqual(portalRequestsSpy.executeRequestParam?.payload as? [String: String], ["relyingParty": "portalhq.io"])
  }
}

// MARK: - getPasskeyStatus tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_getPasskeyStatus_willCall_executeRequest_onlyOnce() async throws {
    // given
    let portalRequestsSpy = PortalRequestsSpy()
    portalRequestsSpy.returnData = try JSONEncoder().encode(MockConstants.mockPasskeyStatus)
    initPasskeyStorage(requests: portalRequestsSpy)

    // and given
    _ = try await storage?.getPasskeyStatus()

    // then
    XCTAssertEqual(portalRequestsSpy.executeCallsCount, 1)
  }

  func test_getPasskeyStatus_willCall_exeuteRequest_passingCorrectUrlPathAndMethod() async throws {
    // given
    let portalRequestsSpy = PortalRequestsSpy()
    portalRequestsSpy.returnData = try JSONEncoder().encode(MockConstants.mockPasskeyStatus)
    initPasskeyStorage(requests: portalRequestsSpy)

    // and given
    _ = try await storage?.getPasskeyStatus()

    // then
    XCTAssertEqual(portalRequestsSpy.executeRequestParam?.method, .get)
    XCTAssertEqual(portalRequestsSpy.executeRequestParam?.url.path(), "/passkeys/status")
  }
}

// MARK: - handleFinishLoginRead tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_handleFinishLoginRead_willThrowCorrectError_whenThereIsNoSessionId() async throws {
    do {
      // given
      _ = try await storage?.handleFinishLoginRead("")
      XCTFail("Expected error not thrown when calling PasskeyStorage.handleFinishLoginRead() when there is no sessionId.")
    } catch {
      // then
      XCTAssertEqual(error as? PasskeyStorageError, PasskeyStorageError.readError)
    }
  }
}

// MARK: - handleFinishLoginWrite tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_handleFinishLoginWrite_willThrowCorrectError_whenThereIsNoSessionId() async throws {
    do {
      // given
      _ = try await storage?.handleFinishLoginWrite("", withValue: "")
      XCTFail("Expected error not thrown when calling PasskeyStorage.handleFinishLoginWrite() when there is no sessionId.")
    } catch {
      // then
      XCTAssertEqual(error as? PasskeyStorageError, PasskeyStorageError.writeError)
    }
  }
}

// MARK: - handleFinishRegistration tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_handleFinishRegistration_willThrowCorrectError_whenThereIsNoSessionId() async throws {
    do {
      // given
      _ = try await storage?.handleFinishRegistration("", withPrivateKey: "")
      XCTFail("Expected error not thrown when calling PasskeyStorage.handleFinishLoginWrite() when there is no sessionId.")
    } catch {
      // then
      XCTAssertEqual(error as? PasskeyStorageError, PasskeyStorageError.writeError)
    }
  }
}

// MARK: -  tests

@available(iOS 16, *)
extension PasskeyStorageTests {}

// MARK: - Credentials test helpers

@available(iOS 16, *)
extension PasskeyStorageTests {
  /// Builds the storage every credentials case uses: the transport under test, a ceremony double
  /// that counts what it was asked to present, and `credentials` injected the way
  /// `PortalMpc.registerBackupMethod(_:withStorage:)` injects it.
  func initPasskeyStorage(requests: PortalRequestsProtocol, credentials: PortalCredentials?) {
    let auth = RecordingPasskeyAuth()
    let storage = PasskeyStorage(auth: auth, encryption: MockPortalEncryption(), requests: requests)
    // Assigning the credential is what installs the transport's 401 hook, so it happens once the
    // transport under test is already in place.
    storage.credentials = credentials
    self.passkeyAuth = auth
    self.storage = storage
    // The ceremony only starts once an anchor is present. Captured weakly so the retain-cycle
    // case can drop the storage without a queued block holding it alive.
    DispatchQueue.main.async { [weak storage] in
      storage?.anchor = MockAuthenticationAnchor()
    }
  }

  /// The body of `POST /passkeys/begin-login`.
  func encodedAuthenticationOptions() throws -> Data {
    try JSONEncoder().encode(MockConstants.mockPasskeyAuthenticationOptions)
  }

  /// The body of `POST /passkeys/begin-registration`.
  func encodedRegistrationOptions() throws -> Data {
    try JSONEncoder().encode(MockConstants.mockPasskeyRegistrationOptions)
  }

  /// The body of `POST /passkeys/finish-login/read`.
  func encodedReadResponse() throws -> Data {
    try JSONEncoder().encode(MockConstants.mockPasskeyReadResponse)
  }

  /// The body of `GET /passkeys/status` for `status`.
  func encodedStatus(_ status: PasskeyStatus) throws -> Data {
    try JSONEncoder().encode(PasskeyStatusResponse(status: status))
  }

  /// The paths of every request the transport recorded, in call order.
  func recordedPaths(_ spy: PortalRequestsSpy) -> [String] {
    spy.executeRequestHistory.map { $0.url.path() }
  }
}

// MARK: - credentials didSet tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_credentials_didSet_willNotInstallUnauthorizedHook() throws {
    // given
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: nil)
    let storage = try XCTUnwrap(self.storage)
    XCTAssertNil(spy.onUnauthorized)

    // and given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    storage.credentials = credentials
    storage.credentials = credentials

    // then: a WebAuthn 401 is not attributed to the Portal session (Android / RN parity), so
    // the storage never wires its transport to the hook
    XCTAssertNil(spy.onUnauthorized)
    XCTAssertEqual(spy.onUnauthorizedSetCount, 0)
  }

  func test_unauthorized_fromWebAuthnEndpoint_willNotInvalidateCredential_orNotifyHost() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.executeThrowableErrorSequence = [PortalRequestsError.unauthorized]
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let recorder = InvalidationListenerRecorder(credentials: credentials)
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(try await storage.getPasskeyStatus(), expected: PortalRequestsError.unauthorized)

    // then: a wrong or cancelled passkey costs the user a retry, never the wallet session
    XCTAssertEqual(credentials.invalidateCalls, 0)
    XCTAssertNoThrow(try credentials.getToken())
    let notified = await waitUntil(timeout: 0.3) { recorder.count > 0 }
    XCTAssertFalse(notified, "A WebAuthn 401 must not tell the host the session ended.")
  }

  func test_credentials_didSet_willNotReplaceExistingHook() throws {
    // given
    let spy = PortalRequestsSpy()
    let marker = PasskeyCallMarker()
    spy.onUnauthorized = { _ in marker.fire() }
    let credentials = MockCredentials(tokenValue: "pk-tok-1")

    // and given
    initPasskeyStorage(requests: spy, credentials: credentials)

    // then: the hook the host already wired is left alone
    XCTAssertEqual(spy.onUnauthorizedSetCount, 1)
    spy.onUnauthorized?(nil)
    XCTAssertEqual(marker.count, 1)
    XCTAssertEqual(credentials.invalidateCalls, 0)
  }

  func test_credentials_didSet_willNotCrash_onNonReportingTransport() async throws {
    // given
    let spy = NonReportingPortalRequestsSpy()
    spy.returnData = try encodedStatus(.RegisteredWithCredential)
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)

    // and given
    let status = try await storage.getPasskeyStatus()

    // then: a transport that cannot report 401s makes installation a silent no-op
    XCTAssertEqual(status, .RegisteredWithCredential)
    XCTAssertEqual(spy.executeCallsCount, 1)
    XCTAssertEqual(spy.bearerTokensSent.first ?? nil, "pk-tok-1")
  }

  func test_credentials_didSet_willNotInstallHook_whenSetToNil() throws {
    // given
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: nil)
    let storage = try XCTUnwrap(self.storage)

    // and given
    storage.credentials = nil

    // then
    XCTAssertNil(spy.onUnauthorized)
    XCTAssertEqual(spy.onUnauthorizedSetCount, 0)
  }

  func test_credentials_didSet_willNotRetainStorage() async throws {
    // given
    let spy = PortalRequestsSpy()
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    initPasskeyStorage(requests: spy, credentials: credentials)
    weak var weakStorage = self.storage

    // and given
    self.storage = nil
    self.passkeyAuth = nil

    // then: assigning a credential leaves nothing behind that keeps the storage alive
    let released = await waitUntil { weakStorage == nil }
    XCTAssertTrue(released, "Assigning a credential must not keep the storage alive.")
  }
}

// MARK: - read credentials tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_read_willSendResolvedToken_onBeginLogin() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)

    // and given
    let key = try await storage.read()

    // then
    XCTAssertEqual(key, MockConstants.mockEncryptionKey)
    XCTAssertEqual(spy.executeRequestHistory.first?.headers["Authorization"], "Bearer pk-tok-1")
    XCTAssertEqual(spy.executeRequestHistory.first?.url.path(), "/passkeys/begin-login")
  }

  func test_read_willSendFreshToken_onFinishLoginRead() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    credentials.onGetToken = { [weak credentials] in
      guard let credentials, credentials.getTokenCalls == 2 else {
        return
      }
      // `MockCredentials` reads `tokenValue` after the hook, so this rotates the second
      // resolution only -- which is the one the finish-login call must pick up.
      credentials.tokenValue = "pk-tok-2"
    }
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)

    // and given
    _ = try await storage.read()

    // then
    XCTAssertEqual(credentials.getTokenCalls, 2)
    XCTAssertEqual(spy.executeRequestHistory.count, 2)
    XCTAssertEqual(spy.executeRequestHistory.last?.headers["Authorization"], "Bearer pk-tok-2")
    XCTAssertEqual(spy.executeRequestHistory.last?.url.path(), "/passkeys/finish-login/read")
  }

  func test_read_willThrowUnavailable_beforeRequest_whenTokenBlank() async throws {
    // given
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: ""))
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(try await storage.read(), expected: PortalCredentialError.unavailable)

    // then: nothing was sent and the user was never prompted
    XCTAssertEqual(spy.executeCallsCount, 0)
    XCTAssertEqual(passkeyAuth?.ceremonyCalls, 0)
  }

  func test_read_willThrowProviderFailure_beforeRequest() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    credentials.onGetToken = { throw PasskeyCredentialProviderError.boom }
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(
      try await storage.read(),
      expected: PortalCredentialError.providerFailure(underlying: PasskeyCredentialProviderError.boom)
    )

    // then
    XCTAssertEqual(spy.executeCallsCount, 0)
    XCTAssertEqual(passkeyAuth?.ceremonyCalls, 0)
  }

  func test_read_willThrowSessionInvalidated_beforeRequest() async throws {
    // given
    let session = MockPortalSession(tokenValue: "pk-tok-1")
    try session.invalidate()
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: session)
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(try await storage.read(), expected: PortalCredentialError.sessionInvalidated)

    // then
    XCTAssertEqual(spy.executeCallsCount, 0)
    XCTAssertEqual(passkeyAuth?.ceremonyCalls, 0)
  }

  func test_read_willThrowNoApiKey_whenCredentialsNil() async throws {
    // given
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: nil)
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(try await storage.read()) { error in
      // then: the historical error is kept so hosts matching on it keep working
      XCTAssertEqual(error as? PasskeyStorageError, PasskeyStorageError.noApiKey)
    }

    XCTAssertEqual(spy.executeCallsCount, 0)
  }
}

// MARK: - write credentials tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_write_willSendResolvedToken_onStatusBeginLoginAndFinishLoginWrite() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [
      encodedStatus(.RegisteredWithCredential),
      encodedAuthenticationOptions(),
      Data()
    ]
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)

    // and given
    let didWrite = try await storage.write(MockConstants.mockEncryptionKey)

    // then
    XCTAssertTrue(didWrite)
    XCTAssertEqual(credentials.getTokenCalls, 3)
    XCTAssertEqual(spy.executeCallsCount, 3)
    XCTAssertEqual(spy.bearerTokensSent, ["pk-tok-1", "pk-tok-1", "pk-tok-1"] as [String?])
    XCTAssertEqual(recordedPaths(spy), ["/passkeys/status", "/passkeys/begin-login", "/passkeys/finish-login/write"])
  }

  func test_write_willSendResolvedToken_onBeginRegistrationAndFinishRegistration() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [
      encodedStatus(.NotRegistered),
      encodedRegistrationOptions(),
      Data()
    ]
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)

    // and given
    let didWrite = try await storage.write(MockConstants.mockEncryptionKey)

    // then
    XCTAssertTrue(didWrite)
    XCTAssertEqual(recordedPaths(spy), ["/passkeys/status", "/passkeys/begin-registration", "/passkeys/finish-registration"])
    XCTAssertEqual(spy.bearerTokensSent, ["pk-tok-1", "pk-tok-1", "pk-tok-1"] as [String?])
    XCTAssertEqual(passkeyAuth?.signUpCalls, 1)
  }

  func test_write_willThrowUnavailable_beforeStatusRequest_whenTokenBlank() async throws {
    // given
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: ""))
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(
      try await storage.write(MockConstants.mockEncryptionKey),
      expected: PortalCredentialError.unavailable
    )

    // then
    XCTAssertEqual(spy.executeCallsCount, 0)
    XCTAssertEqual(passkeyAuth?.ceremonyCalls, 0)
  }

  func test_write_willThrowProviderFailure_beforeStatusRequest() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    credentials.onGetToken = { throw PasskeyCredentialProviderError.boom }
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(
      try await storage.write(MockConstants.mockEncryptionKey),
      expected: PortalCredentialError.providerFailure(underlying: PasskeyCredentialProviderError.boom)
    )

    // then
    XCTAssertEqual(spy.executeCallsCount, 0)
    XCTAssertEqual(passkeyAuth?.ceremonyCalls, 0)
  }
}

// MARK: - sign-in options tests

// These check that `PasskeyStorage` hands the server's `begin-login` options to `signInWith` on
// both sign-in paths. `PasskeyAuthTests` covers the request `PasskeyAuth` builds from them.
@available(iOS 16, *)
extension PasskeyStorageTests {
  /// The `allowCredentials` IDs in `encodedAuthenticationOptions()`.
  static let serverAllowCredentialIds: [String?] = ["test-authentication-credential-id"]

  func test_read_willPassTheServersSignInOptionsToPasskeyAuth() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)

    // and given
    _ = try await storage.read()

    // then
    let auth = try XCTUnwrap(passkeyAuth)
    let listedIds = await MainActor.run { auth.signInOptions.map { $0.publicKey.allowCredentials.map(\.id) } }
    XCTAssertEqual(listedIds, [Self.serverAllowCredentialIds])
  }

  func test_write_willPassTheServersSignInOptionsToPasskeyAuth_whenAPasskeyIsRegistered() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [
      encodedStatus(.RegisteredWithCredential),
      encodedAuthenticationOptions(),
      Data()
    ]
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)

    // and given
    let didWrite = try await storage.write(MockConstants.mockEncryptionKey)

    // then
    XCTAssertTrue(didWrite)
    let auth = try XCTUnwrap(passkeyAuth)
    let listedIds = await MainActor.run { auth.signInOptions.map { $0.publicKey.allowCredentials.map(\.id) } }
    XCTAssertEqual(listedIds, [Self.serverAllowCredentialIds])
  }
}

// MARK: - getPasskeyStatus credentials tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_getPasskeyStatus_willSendResolvedToken() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.returnData = try encodedStatus(.RegisteredWithCredential)
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)

    // and given
    let status = try await storage.getPasskeyStatus()

    // then
    XCTAssertEqual(status, .RegisteredWithCredential)
    XCTAssertEqual(spy.executeRequestHistory.first?.headers["Authorization"], "Bearer pk-tok-1")
    XCTAssertEqual(spy.executeRequestHistory.first?.method, .get)
    XCTAssertEqual(spy.executeRequestHistory.first?.url.path(), "/passkeys/status")
  }

  func test_getPasskeyStatus_willThrowUnavailable_beforeRequest_whenTokenBlank() async throws {
    // given
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: ""))
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(try await storage.getPasskeyStatus(), expected: PortalCredentialError.unavailable)

    // then
    XCTAssertEqual(spy.executeCallsCount, 0)
  }

  func test_getPasskeyStatus_willThrowNoApiKey_whenCredentialsNil() async throws {
    // given
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: nil)
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(try await storage.getPasskeyStatus()) { error in
      // then
      XCTAssertEqual(error as? PasskeyStorageError, PasskeyStorageError.noApiKey)
    }

    XCTAssertEqual(spy.executeCallsCount, 0)
  }
}

// MARK: - beginLogin credentials tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_beginLogin_willSendResolvedToken() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.returnData = try encodedAuthenticationOptions()
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)

    // and given
    _ = try await storage.beginLogin()

    // then
    XCTAssertEqual(spy.executeRequestHistory.first?.headers["Authorization"], "Bearer pk-tok-1")
    XCTAssertEqual(spy.executeRequestHistory.first?.url.path(), "/passkeys/begin-login")
  }

  func test_beginLogin_willThrowUnavailable_beforeRequest_whenTokenBlank() async throws {
    // given
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: ""))
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(try await storage.beginLogin(), expected: PortalCredentialError.unavailable)

    // then
    XCTAssertEqual(spy.executeCallsCount, 0)
  }
}

// MARK: - beginRegistration credentials tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_beginRegistration_willSendResolvedToken() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.returnData = try encodedRegistrationOptions()
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)

    // and given
    _ = try await storage.beginRegistration()

    // then
    XCTAssertEqual(spy.executeRequestHistory.first?.headers["Authorization"], "Bearer pk-tok-1")
    XCTAssertEqual(spy.executeRequestHistory.first?.url.path(), "/passkeys/begin-registration")
  }

  func test_beginRegistration_willThrowUnavailable_beforeRequest_whenTokenBlank() async throws {
    // given
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: ""))
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(try await storage.beginRegistration(), expected: PortalCredentialError.unavailable)

    // then
    XCTAssertEqual(spy.executeCallsCount, 0)
  }
}

// MARK: - handleFinishLoginRead credentials tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_handleFinishLoginRead_willSendResolvedToken() async throws {
    // given: `sessionId` is private and only a full ceremony sets it, so one `read()` seeds it
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [
      encodedAuthenticationOptions(),
      encodedReadResponse(),
      encodedReadResponse()
    ]
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)
    _ = try await storage.read()

    // and given
    let key = try await storage.handleFinishLoginRead(MockConstants.mockPasskeyAssertion)

    // then
    XCTAssertEqual(key, MockConstants.mockEncryptionKey)
    XCTAssertEqual(spy.executeRequestHistory.last?.headers["Authorization"], "Bearer pk-tok-1")
    XCTAssertEqual(spy.executeRequestHistory.last?.url.path(), "/passkeys/finish-login/read")
    XCTAssertEqual(spy.executeRequestHistory.last?.payload as? [String: String], [
      "assertion": MockConstants.mockPasskeyAssertion,
      "sessionId": "test-session-id",
      "relyingParty": "portalhq.io"
    ])
  }

  func test_handleFinishLoginRead_willThrowUnavailable_beforeRequest_whenTokenBlank() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)
    _ = try await storage.read()
    let requestsBefore = spy.executeCallsCount
    credentials.tokenValue = ""

    // and given
    await XCTAssertThrowsAsync(
      try await storage.handleFinishLoginRead(MockConstants.mockPasskeyAssertion),
      expected: PortalCredentialError.unavailable
    )

    // then
    XCTAssertEqual(spy.executeCallsCount, requestsBefore)
  }

  func test_handleFinishLoginRead_willThrowReadError_whenNoSessionId() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(try await storage.handleFinishLoginRead(MockConstants.mockPasskeyAssertion)) { error in
      // then
      XCTAssertEqual(error as? PasskeyStorageError, PasskeyStorageError.readError)
    }

    // and then: local validation runs before the credential is touched at all
    XCTAssertEqual(spy.executeCallsCount, 0)
    XCTAssertEqual(credentials.getTokenCalls, 0)
  }
}

// MARK: - handleFinishLoginWrite credentials tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_handleFinishLoginWrite_willSendResolvedToken() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [
      encodedAuthenticationOptions(),
      encodedReadResponse(),
      Data()
    ]
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)
    _ = try await storage.read()

    // and given
    let didWrite = try await storage.handleFinishLoginWrite(
      MockConstants.mockPasskeyAssertion,
      withValue: MockConstants.mockEncryptionKey
    )

    // then
    XCTAssertTrue(didWrite)
    XCTAssertEqual(spy.executeRequestHistory.last?.headers["Authorization"], "Bearer pk-tok-1")
    XCTAssertEqual(spy.executeRequestHistory.last?.url.path(), "/passkeys/finish-login/write")
  }

  func test_handleFinishLoginWrite_willThrowUnavailable_beforeRequest_whenTokenBlank() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)
    _ = try await storage.read()
    let requestsBefore = spy.executeCallsCount
    credentials.tokenValue = ""

    // and given
    await XCTAssertThrowsAsync(
      try await storage.handleFinishLoginWrite(MockConstants.mockPasskeyAssertion, withValue: MockConstants.mockEncryptionKey),
      expected: PortalCredentialError.unavailable
    )

    // then
    XCTAssertEqual(spy.executeCallsCount, requestsBefore)
  }

  func test_handleFinishLoginWrite_willThrowWriteError_whenNoSessionId() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(
      try await storage.handleFinishLoginWrite(MockConstants.mockPasskeyAssertion, withValue: MockConstants.mockEncryptionKey)
    ) { error in
      // then
      XCTAssertEqual(error as? PasskeyStorageError, PasskeyStorageError.writeError)
    }

    XCTAssertEqual(spy.executeCallsCount, 0)
    XCTAssertEqual(credentials.getTokenCalls, 0)
  }
}

// MARK: - handleFinishRegistration credentials tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_handleFinishRegistration_willSendResolvedToken() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [
      encodedAuthenticationOptions(),
      encodedReadResponse(),
      Data()
    ]
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)
    _ = try await storage.read()

    // and given
    let didWrite = try await storage.handleFinishRegistration(
      MockConstants.mockPasskeyAttestation,
      withPrivateKey: MockConstants.mockEncryptionKey
    )

    // then
    XCTAssertTrue(didWrite)
    XCTAssertEqual(spy.executeRequestHistory.last?.headers["Authorization"], "Bearer pk-tok-1")
    XCTAssertEqual(spy.executeRequestHistory.last?.url.path(), "/passkeys/finish-registration")
  }

  func test_handleFinishRegistration_willThrowUnavailable_beforeRequest_whenTokenBlank() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)
    _ = try await storage.read()
    let requestsBefore = spy.executeCallsCount
    credentials.tokenValue = ""

    // and given
    await XCTAssertThrowsAsync(
      try await storage.handleFinishRegistration(MockConstants.mockPasskeyAttestation, withPrivateKey: MockConstants.mockEncryptionKey),
      expected: PortalCredentialError.unavailable
    )

    // then
    XCTAssertEqual(spy.executeCallsCount, requestsBefore)
  }

  func test_handleFinishRegistration_willThrowWriteError_whenNoSessionId() async throws {
    // given
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: credentials)
    let storage = try XCTUnwrap(self.storage)

    // and given
    await XCTAssertThrowsAsync(
      try await storage.handleFinishRegistration(MockConstants.mockPasskeyAttestation, withPrivateKey: MockConstants.mockEncryptionKey)
    ) { error in
      // then
      XCTAssertEqual(error as? PasskeyStorageError, PasskeyStorageError.writeError)
    }

    XCTAssertEqual(spy.executeCallsCount, 0)
    XCTAssertEqual(credentials.getTokenCalls, 0)
  }
}

// MARK: - apiKey bridge tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_apiKey_set_willWrapStaticCredentials_andNotInstallHook() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    initPasskeyStorage(requests: spy, credentials: nil)
    let storage = try XCTUnwrap(self.storage)

    // and given
    storage.apiKey = MockConstants.mockApiKey

    // then
    XCTAssertTrue(storage.credentials is StaticCredentials)
    XCTAssertEqual(spy.onUnauthorizedSetCount, 0)
    _ = try await storage.read()
    XCTAssertEqual(spy.executeRequestHistory.first?.headers["Authorization"], "Bearer test-api-key")
  }

  func test_apiKey_get_willReturnEmpty_forSessionCredentials() throws {
    // given
    initPasskeyStorage(requests: PortalRequestsSpy(), credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)

    // then: the bridge reports the absence of a static key rather than leaking a session token
    XCTAssertEqual(storage.apiKey, "")
  }

  func test_apiKey_set_nil_willClearCredentials() async throws {
    // given
    let spy = PortalRequestsSpy()
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)

    // and given
    storage.apiKey = nil

    // then
    XCTAssertNil(storage.credentials)
    await XCTAssertThrowsAsync(try await storage.read()) { error in
      XCTAssertEqual(error as? PasskeyStorageError, PasskeyStorageError.noApiKey)
    }
    XCTAssertEqual(spy.executeCallsCount, 0)
  }
}

// MARK: - secret handling tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_read_errorDescription_andPayload_willNotContainToken() async throws {
    var descriptions: [String] = []

    // given: the blank-token path
    initPasskeyStorage(requests: PortalRequestsSpy(), credentials: MockCredentials(tokenValue: "   "))
    let blankStorage = try XCTUnwrap(self.storage)
    await XCTAssertThrowsAsync(try await blankStorage.read()) { error in
      descriptions.append(error.localizedDescription)
      descriptions.append((error as? LocalizedError)?.errorDescription ?? "")
    }

    // and given: the provider-failure path
    let failing = MockCredentials(tokenValue: "pk-tok-1")
    failing.onGetToken = { throw PasskeyCredentialProviderError.boom }
    initPasskeyStorage(requests: PortalRequestsSpy(), credentials: failing)
    let failingStorage = try XCTUnwrap(self.storage)
    await XCTAssertThrowsAsync(try await failingStorage.read()) { error in
      descriptions.append(error.localizedDescription)
      descriptions.append((error as? LocalizedError)?.errorDescription ?? "")
    }

    // and given: a successful read, whose requests must carry the token only as a bearer
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)
    _ = try await storage.read()

    // then
    XCTAssertFalse(descriptions.isEmpty)
    for description in descriptions {
      XCTAssertFalse(description.contains("pk-tok-1"), "An error description leaked the bearer: \(description)")
    }
    XCTAssertEqual(spy.executeRequestHistory.count, 2)
    for request in spy.executeRequestHistory {
      XCTAssertFalse(request.url.absoluteString.contains("pk-tok-1"), "The token must never reach the URL.")
      let payload = request.payload as? [String: String] ?? [:]
      for (key, value) in payload {
        XCTAssertNotEqual(value, "pk-tok-1", "The token must never be sent in the payload (key: \(key)).")
      }
    }
  }

  func test_passkeyStorage_willNotLogToken() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let logger = try XCTUnwrap(recordingLogger)
    logger.reset()

    // and given: no strong local reference, so the storage can be released below
    _ = try await self.storage?.read()
    self.storage = nil
    self.passkeyAuth = nil

    // then: the sink is proven live by the deinit line, and nothing it saw was the bearer
    let logged = await waitUntil { logger.contains("PasskeyStorage is being deallocated") }
    XCTAssertTrue(logged, "Expected the storage to log on deallocation; otherwise this is vacuous.")
    logger.assertNoSecret("pk-tok-1")
  }
}

// MARK: - public mock compatibility tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  func test_mockPasskeyStorage_willStillBuild_andAcceptCredentials() async throws {
    // given
    let mockStorage = MockPasskeyStorage()
    let credentials = MockCredentials(tokenValue: "pk-tok-1")

    // and given
    mockStorage.credentials = credentials

    // then
    XCTAssertTrue(mockStorage.credentials === credentials)
    let key = try await mockStorage.read()
    XCTAssertEqual(key, MockConstants.mockEncryptionKey)
  }
}

// MARK: - presentation anchor tests

/// Asserts that `operation` throws `PasskeyStorageError.noPresentationAnchor`, and fails instead
/// of hanging the suite when it never returns (the bug these cases guard against).
func assertThrowsNoPresentationAnchor<T>(
  _ operation: @escaping @Sendable () async throws -> T,
  file: StaticString = #filePath,
  line: UInt = #line
) async {
  do {
    let value = try await withTimeout { try await operation() }
    XCTFail(value == nil ? "The call never returned." : "Expected noPresentationAnchor, but the call succeeded.", file: file, line: line)
  } catch {
    XCTAssertEqual(error as? PasskeyStorageError, .noPresentationAnchor, file: file, line: line)
  }
}

/// A `PortalRequestsSpy` that first runs `onExecute` on the main actor with each request's path,
/// so a case can change state at an exact point in a passkey operation.
@available(iOS 16, *)
final class HookedPortalRequests: PortalRequestsProtocol {
  let spy = PortalRequestsSpy()
  var onExecute: (@MainActor (String) -> Void)?

  func execute<ResponseType>(request: PortalBaseRequestProtocol, mappingInResponse response: ResponseType.Type) async throws -> ResponseType where ResponseType: Decodable {
    await self.onExecute?(request.url.path())
    return try await self.spy.execute(request: request, mappingInResponse: response)
  }

  func execute(request: PortalBaseRequestProtocol) async throws -> Data {
    await self.onExecute?(request.url.path())
    return try await self.spy.execute(request: request)
  }

  func postMultiPartData(_ from: URL, withBearerToken: String, andPayload: String, usingBoundary: String) async throws -> Data {
    try await self.spy.postMultiPartData(from, withBearerToken: withBearerToken, andPayload: andPayload, usingBoundary: usingBoundary)
  }

  func delete(_ from: URL, withBearerToken: String?) async throws -> Data {
    try await self.spy.delete(from, withBearerToken: withBearerToken)
  }

  func get(_ from: URL, withBearerToken: String?) async throws -> Data {
    try await self.spy.get(from, withBearerToken: withBearerToken)
  }

  func patch(_ from: URL, withBearerToken: String?, andPayload: Codable) async throws -> Data {
    try await self.spy.patch(from, withBearerToken: withBearerToken, andPayload: andPayload)
  }

  func put(_ from: URL, withBearerToken: String?, andPayload: Codable) async throws -> Data {
    try await self.spy.put(from, withBearerToken: withBearerToken, andPayload: andPayload)
  }

  func post(_ from: URL, withBearerToken: String?, andPayload: Codable?) async throws -> Data {
    try await self.spy.post(from, withBearerToken: withBearerToken, andPayload: andPayload)
  }
}

// `PasskeyAuth` is main actor-isolated: it conforms to the AuthenticationServices protocols, which
// the iOS 26 SDK marks `@MainActor`. These cases build and inspect it, so they run there too.
@available(iOS 16, *)
@MainActor
extension PasskeyStorageTests {
  /// A storage that was never given an anchor. Kept out of `self.storage` on purpose: `setUp`
  /// queues a block that sets an anchor on whatever `self.storage` holds when it runs.
  func makeStorageWithoutAnchor(requests: PortalRequestsProtocol, credentials: PortalCredentials) -> (PasskeyStorage, RecordingPasskeyAuth) {
    let auth = RecordingPasskeyAuth()
    let storage = PasskeyStorage(auth: auth, encryption: MockPortalEncryption(), requests: requests)
    storage.credentials = credentials
    return (storage, auth)
  }

  /// A storage that has an anchor until the request to `path` is sent, which is after the
  /// up-front check and before the prompt would start.
  func makeStorageLosingAnchor(at path: String, responses: [Data]) -> (PasskeyStorage, RecordingPasskeyAuth, PortalRequestsSpy) {
    let requests = HookedPortalRequests()
    requests.spy.executeReturnDataSequence = responses
    let auth = RecordingPasskeyAuth()
    let storage = PasskeyStorage(auth: auth, encryption: MockPortalEncryption(), requests: requests)
    storage.credentials = MockCredentials(tokenValue: "pk-tok-1")
    storage.anchor = MockAuthenticationAnchor()
    requests.onExecute = { [weak storage] requestPath in
      if requestPath == path {
        storage?.anchor = nil
      }
    }
    return (storage, auth, requests.spy)
  }

  func test_read_willThrowNoPresentationAnchor_beforeAnyRequest_whenNoAnchorIsSet() async throws {
    // given: responses that would carry the call as far as the prompt if nothing stopped it
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let (storage, auth) = makeStorageWithoutAnchor(requests: spy, credentials: credentials)

    // and given
    await assertThrowsNoPresentationAnchor { try await storage.read() }

    // then
    XCTAssertEqual(spy.executeCallsCount, 0)
    XCTAssertEqual(credentials.getTokenCalls, 0)
    XCTAssertEqual(auth.ceremonyCalls, 0)
  }

  // The check runs before `write()` reads the status, so it covers the sign-in and registration
  // branches alike; the "cleared before prompt" cases below cover each branch's prompt step.
  func test_write_willThrowNoPresentationAnchor_beforeAnyRequest_whenNoAnchorIsSet() async throws {
    // given: responses that would carry the call as far as the prompt if nothing stopped it
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedStatus(.RegisteredWithCredential), encodedAuthenticationOptions(), Data()]
    let credentials = MockCredentials(tokenValue: "pk-tok-1")
    let (storage, auth) = makeStorageWithoutAnchor(requests: spy, credentials: credentials)

    // and given
    await assertThrowsNoPresentationAnchor { try await storage.write(MockConstants.mockEncryptionKey) }

    // then
    XCTAssertEqual(spy.executeCallsCount, 0)
    XCTAssertEqual(credentials.getTokenCalls, 0)
    XCTAssertEqual(auth.ceremonyCalls, 0)
  }

  func test_validateOperations_willThrowNoPresentationAnchor_whenNoAnchorIsSet() async throws {
    // given
    let spy = PortalRequestsSpy()
    let (storage, _) = makeStorageWithoutAnchor(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))

    // and given
    await assertThrowsNoPresentationAnchor { try await storage.validateOperations() }

    // then
    XCTAssertEqual(spy.executeCallsCount, 0)
  }

  func test_errorDescription_explainsNoPresentationAnchor_andKeepsTheSharedDefaultForOtherCases() {
    // given
    let otherCases: [PasskeyStorageError] = [.mustExtendStorageClass, .fileNotFound, .writeError, .readError, .noApiKey, .unableToRetrieveClient]

    // then
    for error in otherCases {
      let expected = "PortalSwift.PasskeyStorageError.\(error)"
      XCTAssertEqual(error.errorDescription, expected)
      XCTAssertEqual(error.localizedDescription, expected)
    }
    let anchorDescription = PasskeyStorageError.noPresentationAnchor.errorDescription
    XCTAssertEqual(anchorDescription, "No presentation anchor is set for the passkey prompt. Call `portal.setPasskeyAuthenticationAnchor(_:)` with the window to show it in.")
    XCTAssertEqual(PasskeyStorageError.noPresentationAnchor.localizedDescription, anchorDescription)
  }

  func test_read_willThrowNoPresentationAnchor_whenAnchorIsClearedBeforePrompt() async throws {
    // given
    let (storage, auth, spy) = try makeStorageLosingAnchor(at: "/passkeys/begin-login", responses: [encodedAuthenticationOptions()])

    // and given
    await assertThrowsNoPresentationAnchor { try await storage.read() }

    // then
    XCTAssertEqual(recordedPaths(spy), ["/passkeys/begin-login"])
    XCTAssertEqual(auth.ceremonyCalls, 0)
  }

  func test_write_signIn_willThrowNoPresentationAnchor_whenAnchorIsClearedBeforePrompt() async throws {
    // given
    let (storage, auth, spy) = try makeStorageLosingAnchor(
      at: "/passkeys/begin-login",
      responses: [encodedStatus(.RegisteredWithCredential), encodedAuthenticationOptions()]
    )

    // and given
    await assertThrowsNoPresentationAnchor { try await storage.write(MockConstants.mockEncryptionKey) }

    // then
    XCTAssertEqual(recordedPaths(spy), ["/passkeys/status", "/passkeys/begin-login"])
    XCTAssertEqual(auth.ceremonyCalls, 0)
  }

  func test_write_registration_willThrowNoPresentationAnchor_whenAnchorIsClearedBeforePrompt() async throws {
    // given
    let (storage, auth, spy) = try makeStorageLosingAnchor(
      at: "/passkeys/begin-registration",
      responses: [encodedStatus(.NotRegistered), encodedRegistrationOptions()]
    )

    // and given
    await assertThrowsNoPresentationAnchor { try await storage.write(MockConstants.mockEncryptionKey) }

    // then
    XCTAssertEqual(recordedPaths(spy), ["/passkeys/status", "/passkeys/begin-registration"])
    XCTAssertEqual(auth.ceremonyCalls, 0)
  }

  func test_read_willSucceed_afterAnchorIsSet_followingNoPresentationAnchor() async throws {
    // given
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [encodedAuthenticationOptions(), encodedReadResponse()]
    let (storage, auth) = makeStorageWithoutAnchor(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    await assertThrowsNoPresentationAnchor { try await storage.read() }

    // and given
    storage.anchor = MockAuthenticationAnchor()
    // Release the window here, on the main actor, not wherever the last storage reference goes,
    // even if the case fails early.
    defer { storage.anchor = nil }
    let key = try await withTimeout { try await storage.read() }

    // then
    XCTAssertEqual(key, MockConstants.mockEncryptionKey)
    XCTAssertEqual(auth.signInCalls, 1)
  }
}

// MARK: - PasskeyAuth prompt tests

/// An `ASAuthorizationController` that records how it was asked to perform instead of showing
/// anything, so a case can drive a real `PasskeyAuth` prompt and then answer it.
@available(iOS 16, *)
final class FakeAuthorizationController: ASAuthorizationController {
  /// One entry per `performRequests` call: whether it asked for immediately available
  /// credentials only.
  private(set) var performCalls: [Bool] = []

  override func performRequests() {
    self.performCalls.append(false)
  }

  override func performRequests(options: ASAuthorizationController.RequestOptions) {
    self.performCalls.append(options.contains(.preferImmediatelyAvailableCredentials))
  }
}

/// Hands out a `FakeAuthorizationController` per prompt and keeps them, in creation order.
/// Lock-guarded because `waitUntil` reads the list off the main actor while prompts are started
/// on it.
@available(iOS 16, *)
final class FakeAuthorizationControllerFactory {
  private let lock = NSLock()
  private var _controllers: [FakeAuthorizationController] = []

  var controllers: [FakeAuthorizationController] {
    self.lock.lock()
    defer { self.lock.unlock() }
    return self._controllers
  }

  func make(_ requests: [ASAuthorizationRequest]) -> ASAuthorizationController {
    let controller = FakeAuthorizationController(authorizationRequests: requests)
    self.lock.lock()
    self._controllers.append(controller)
    self.lock.unlock()
    return controller
  }
}

@available(iOS 16, *)
@MainActor
extension PasskeyStorageTests {
  func makeAuthorizationController() -> ASAuthorizationController {
    let request = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: "portalhq.io")
      .createCredentialAssertionRequest(challenge: Data("challenge".utf8))
    return ASAuthorizationController(authorizationRequests: [request])
  }

  /// Starts a caller waiting on `controller`'s prompt, the way `PasskeyStorage` and `signInWith`
  /// do minus `performRequests`, and returns once the prompt is registered.
  func startCaller(on controller: ASAuthorizationController, of auth: PasskeyAuth) async -> Task<String, Error> {
    let registered = AsyncGate()
    let caller = Task { @MainActor in
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
        auth.continuation = continuation
        XCTAssertTrue(auth.registerPrompt(controller))
        registered.open()
      }
    }
    await registered.wait()
    return caller
  }

  /// The error `caller` ended with, or `nil` if it returned. Fails the test if it never finished.
  func error(of caller: Task<String, Error>, file: StaticString = #filePath, line: UInt = #line) async -> Error? {
    do {
      let value = try await withTimeout { try await caller.value }
      if value == nil {
        XCTFail("The caller was never resumed.", file: file, line: line)
      }
      return nil
    } catch {
      return error
    }
  }

  func test_passkeyAuth_willResumeCallerOnce_whenControllerReportsTwice() async throws {
    // given
    let auth = PasskeyAuth()
    auth.authenticationAnchor = MockAuthenticationAnchor()
    let controller = makeAuthorizationController()
    let caller = await startCaller(on: controller, of: auth)

    // and given: a second report must not resume the same caller again, which would trap
    auth.authorizationController(controller: controller, didCompleteWithError: ASAuthorizationError(.canceled))
    auth.authorizationController(controller: controller, didCompleteWithError: ASAuthorizationError(.canceled))

    // then
    let error = await error(of: caller)
    XCTAssertEqual((error as? ASAuthorizationError)?.code, .canceled)
  }

  func test_passkeyAuth_willResumeEachOverlappingCaller_fromItsOwnController() async throws {
    // given: two prompts running at once
    let auth = PasskeyAuth()
    auth.authenticationAnchor = MockAuthenticationAnchor()
    let first = makeAuthorizationController()
    let second = makeAuthorizationController()
    let firstCaller = await startCaller(on: first, of: auth)
    let secondCaller = await startCaller(on: second, of: auth)

    // and given: the second prompt ends first
    auth.authorizationController(controller: second, didCompleteWithError: ASAuthorizationError(.canceled))
    auth.authorizationController(controller: first, didCompleteWithError: ASAuthorizationError(.failed))

    // then: each caller gets its own controller's outcome
    let secondError = await error(of: secondCaller)
    let firstError = await error(of: firstCaller)
    XCTAssertEqual((secondError as NSError?)?.code, ASAuthorizationError.Code.canceled.rawValue)
    XCTAssertEqual((firstError as NSError?)?.code, ASAuthorizationError.Code.failed.rawValue)
  }

  func test_passkeyAuth_registerPrompt_willResumeCallerWithNoPresentationAnchor_whenNoAnchorIsSet() async throws {
    // given
    let auth = PasskeyAuth()
    let controller = makeAuthorizationController()

    // and given
    let caller = Task { @MainActor in
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
        auth.continuation = continuation
        XCTAssertFalse(auth.registerPrompt(controller))
      }
    }

    // then
    let error = await error(of: caller)
    XCTAssertEqual(error as? PasskeyStorageError, .noPresentationAnchor)
    XCTAssertNil(auth.continuation)
  }

  func test_passkeyAuth_presentationAnchor_willReturnTheAnchorThePromptStartedWith() async throws {
    // given
    let auth = PasskeyAuth()
    let anchor = MockAuthenticationAnchor()
    auth.authenticationAnchor = anchor
    let controller = makeAuthorizationController()
    let caller = await startCaller(on: controller, of: auth)

    // and given: the app clears its anchor while the prompt runs
    auth.authenticationAnchor = nil

    // then
    XCTAssertTrue(auth.presentationAnchor(for: controller) === anchor)
    auth.authorizationController(controller: controller, didCompleteWithError: ASAuthorizationError(.canceled))
    _ = await error(of: caller)
  }

  /// Sign-in options whose challenge is valid base64url, which `signInWith` decodes. The shared
  /// `MockConstants` challenge is not, so it can't drive the real `signInWith`.
  func makeSignInOptions() -> AuthenticationOptions {
    AuthenticationOptions(publicKey: AuthenticationOptions.PublicKey(
      challenge: Data("sign-in-challenge".utf8).toBase64Url(),
      timeout: 60000,
      rpId: "portalhq.io",
      allowCredentials: [],
      userVerification: "preferred"
    ))
  }

  /// Registration options whose challenge is valid base64url, which `signUpWith` decodes.
  func makeSignUpOptions() -> RegistrationOptions {
    RegistrationOptions(publicKey: PublicKeyOptions(
      rp: RelyingParty(name: "Portal", id: "portalhq.io"),
      user: User(name: "Backup", displayName: "Backup", id: "user-id"),
      challenge: Data("sign-up-challenge".utf8).toBase64Url(),
      pubKeyCredParams: nil,
      timeout: 60000,
      authenticatorSelection: nil,
      attestation: nil
    ))
  }

  /// Waits until `factory` has built at least `count` controllers and returns them. Throws, which
  /// ends the case with a failure, when they don't arrive, so callers can index the result.
  func waitForControllers(_ count: Int, from factory: FakeAuthorizationControllerFactory) async throws -> [FakeAuthorizationController] {
    let arrived = await waitUntil { factory.controllers.count >= count }
    return try XCTUnwrap(arrived ? factory.controllers : nil, "Expected \(count) passkey prompt(s) to start.")
  }

  func test_passkeyAuth_signInWith_willStartPromptOnItsController_andResumeCallerFromIt() async throws {
    // given
    let auth = PasskeyAuth()
    let anchor = MockAuthenticationAnchor()
    auth.authenticationAnchor = anchor
    let factory = FakeAuthorizationControllerFactory()
    auth.makeController = { factory.make($0) }
    let options = makeSignInOptions()

    // and given
    let caller = Task { @MainActor in
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
        auth.continuation = continuation
        auth.signInWith(options, preferImmediatelyAvailableCredentials: true)
      }
    }
    let controller = try await waitForControllers(1, from: factory)[0]

    // then: the prompt started on that controller, wired to this auth
    XCTAssertEqual(controller.performCalls, [true])
    XCTAssertTrue(controller.delegate === auth)
    XCTAssertTrue(controller.presentationContextProvider === auth)
    XCTAssertTrue(auth.presentationAnchor(for: controller) === anchor)
    XCTAssertNil(auth.continuation)

    // and then: the controller's outcome reaches the caller
    auth.authorizationController(controller: controller, didCompleteWithError: ASAuthorizationError(.canceled))
    let error = await error(of: caller)
    XCTAssertEqual((error as? ASAuthorizationError)?.code, .canceled)
  }

  func test_passkeyAuth_signInWith_willAllowOnlyTheServersPasskeys_onTheRequestItPerforms() async throws {
    // given: sign-in options that list two passkeys
    let auth = PasskeyAuth()
    auth.authenticationAnchor = MockAuthenticationAnchor()
    let factory = FakeAuthorizationControllerFactory()
    auth.makeController = { factory.make($0) }
    let listedIds = [Data([0xFB, 0xFF, 0xBF, 0x01]), Data(repeating: 0x2A, count: 16)]
    let options = AuthenticationOptions(publicKey: AuthenticationOptions.PublicKey(
      challenge: Data("sign-in-challenge".utf8).toBase64Url(),
      timeout: 60000,
      rpId: "portalhq.io",
      allowCredentials: listedIds.map { AuthenticationOptions.Credential(type: "public-key", id: $0.toBase64Url()) },
      userVerification: "preferred"
    ))

    // and given
    let caller = Task { @MainActor in
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
        auth.continuation = continuation
        auth.signInWith(options, preferImmediatelyAvailableCredentials: true)
      }
    }
    let controller = try await waitForControllers(1, from: factory)[0]

    // then: the request the prompt performs allows only the listed passkeys
    XCTAssertEqual(controller.authorizationRequests.count, 1)
    let request = try XCTUnwrap(controller.authorizationRequests.first as? ASAuthorizationPlatformPublicKeyCredentialAssertionRequest)
    XCTAssertEqual(request.allowedCredentials.map(\.credentialID), listedIds)

    // and then: end the prompt so the caller returns
    auth.authorizationController(controller: controller, didCompleteWithError: ASAuthorizationError(.canceled))
    _ = await error(of: caller)
  }

  func test_passkeyAuth_signUpWith_willStartPromptWithoutPreferringImmediateCredentials() async throws {
    // given
    let auth = PasskeyAuth()
    auth.authenticationAnchor = MockAuthenticationAnchor()
    let factory = FakeAuthorizationControllerFactory()
    auth.makeController = { factory.make($0) }
    let options = makeSignUpOptions()

    // and given
    let caller = Task { @MainActor in
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
        auth.continuation = continuation
        auth.signUpWith(options)
      }
    }
    let controller = try await waitForControllers(1, from: factory)[0]

    // then
    XCTAssertEqual(controller.performCalls, [false])
    auth.authorizationController(controller: controller, didCompleteWithError: ASAuthorizationError(.canceled))
    let error = await error(of: caller)
    XCTAssertEqual((error as? ASAuthorizationError)?.code, .canceled)
  }

  func test_passkeyAuth_signInWith_willNotStartPrompt_whenNoAnchorIsSet() async throws {
    // given
    let auth = PasskeyAuth()
    let factory = FakeAuthorizationControllerFactory()
    auth.makeController = { factory.make($0) }
    let options = makeSignInOptions()

    // and given
    let caller = Task { @MainActor in
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
        auth.continuation = continuation
        auth.signInWith(options, preferImmediatelyAvailableCredentials: true)
      }
    }

    // then
    let error = await error(of: caller)
    XCTAssertEqual(error as? PasskeyStorageError, .noPresentationAnchor)
    XCTAssertTrue(factory.controllers.allSatisfy { $0.performCalls.isEmpty })
  }

  func test_read_willResumeEachOverlappingCall_fromItsOwnPrompt() async throws {
    // given: a real `PasskeyAuth` whose prompts run on fake controllers
    let auth = PasskeyAuth()
    auth.authenticationAnchor = MockAuthenticationAnchor()
    defer { auth.authenticationAnchor = nil }
    let factory = FakeAuthorizationControllerFactory()
    auth.makeController = { factory.make($0) }
    let spy = PortalRequestsSpy()
    let beginLogin = try JSONEncoder().encode(WebAuthnAuthenticationOption(options: makeSignInOptions(), sessionId: "test-session-id"))
    spy.executeReturnDataSequence = [beginLogin, beginLogin]
    let storage = PasskeyStorage(auth: auth, encryption: MockPortalEncryption(), requests: spy)
    storage.credentials = MockCredentials(tokenValue: "pk-tok-1")

    // and given: two reads whose prompts are both on screen
    let firstRead = Task { try await storage.read() }
    _ = try await waitForControllers(1, from: factory)
    let secondRead = Task { try await storage.read() }
    let controllers = try await waitForControllers(2, from: factory)

    // and given: the second prompt ends first
    auth.authorizationController(controller: controllers[1], didCompleteWithError: ASAuthorizationError(.canceled))
    auth.authorizationController(controller: controllers[0], didCompleteWithError: ASAuthorizationError(.failed))

    // then: neither read hangs, and each gets its own prompt's outcome
    let secondError = await error(of: secondRead)
    let firstError = await error(of: firstRead)
    XCTAssertEqual((secondError as NSError?)?.code, ASAuthorizationError.Code.canceled.rawValue)
    XCTAssertEqual((firstError as NSError?)?.code, ASAuthorizationError.Code.failed.rawValue)
  }

  func test_passkeyAuth_presentationAnchor_forUnknownController_willReturnCurrentAnchor_orFallBackWithoutTrapping() {
    // given
    let auth = PasskeyAuth()
    let anchor = MockAuthenticationAnchor()
    auth.authenticationAnchor = anchor

    // then: a controller with no pending prompt gets the current anchor
    XCTAssertTrue(auth.presentationAnchor(for: makeAuthorizationController()) === anchor)

    // and then: with no anchor at all, the call returns (a fallback window) instead of trapping
    // on a force-unwrap; that it returns at all is what this part checks
    auth.authenticationAnchor = nil
    XCTAssertFalse(auth.presentationAnchor(for: makeAuthorizationController()) === anchor)
  }
}

// MARK: - 2xx error envelope tests

@available(iOS 16, *)
extension PasskeyStorageTests {
  private static let errorEnvelope = #"{"error":"Unable to store the encryption key."}"#

  /// A storage with a session id: `read()` ran with the begin-login and finish-login/read answers,
  /// and the next request answers with `writeResponse`.
  private func storageReadyToWrite(answering writeResponse: Data) async throws -> PasskeyStorage {
    let spy = PortalRequestsSpy()
    spy.executeReturnDataSequence = try [
      encodedAuthenticationOptions(),
      encodedReadResponse(),
      writeResponse
    ]
    initPasskeyStorage(requests: spy, credentials: MockCredentials(tokenValue: "pk-tok-1"))
    let storage = try XCTUnwrap(self.storage)
    _ = try await storage.read()
    return storage
  }

  func test_handleFinishLoginWrite_throwsA200ErrorEnvelope_insteadOfReportingTheKeyStored() async throws {
    let storage = try await storageReadyToWrite(answering: Data(Self.errorEnvelope.utf8))

    do {
      let didWrite = try await storage.handleFinishLoginWrite(MockConstants.mockPasskeyAssertion, withValue: MockConstants.mockEncryptionKey)
      XCTFail("Expected the envelope to fail the write, got \(didWrite)")
    } catch {
      let requestsError = try XCTUnwrap(error as? PortalRequestsError)
      guard case let .clientError(message, url) = requestsError else {
        return XCTFail("Expected a clientError, got \(requestsError)")
      }
      XCTAssertEqual(message, "200 - \(Self.errorEnvelope)")
      XCTAssertTrue(url.hasSuffix("/passkeys/finish-login/write"), url)
    }
  }

  func test_handleFinishRegistration_throwsA200ErrorEnvelope_insteadOfReportingTheKeyStored() async throws {
    let storage = try await storageReadyToWrite(answering: Data(Self.errorEnvelope.utf8))

    do {
      let didWrite = try await storage.handleFinishRegistration(MockConstants.mockPasskeyAttestation, withPrivateKey: MockConstants.mockEncryptionKey)
      XCTFail("Expected the envelope to fail the registration, got \(didWrite)")
    } catch {
      let requestsError = try XCTUnwrap(error as? PortalRequestsError)
      guard case let .clientError(message, url) = requestsError else {
        return XCTFail("Expected a clientError, got \(requestsError)")
      }
      XCTAssertEqual(message, "200 - \(Self.errorEnvelope)")
      XCTAssertTrue(url.hasSuffix("/passkeys/finish-registration"), url)
    }
  }
}
