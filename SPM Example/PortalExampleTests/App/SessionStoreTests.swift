//
//  SessionStoreTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class SessionStoreTests: XCTestCase {
  private let suite = "SessionStoreTests"
  private let storage = FakeStorage()
  private let connection = FakeConnection()
  private let masker = Masker()
  private var settings: AppSettings!

  override func setUp() async throws {
    let store = try XCTUnwrap(UserDefaults(suiteName: suite))
    store.removePersistentDomain(forName: suite)
    settings = AppSettings(store: store, launch: LaunchOptions(values: [:]), firstLaunch: AppOptions())
  }

  private func session(_ backend: FakeBackend = FakeBackend()) -> SessionStore {
    SessionStore(
      settings: settings, connection: connection, storage: storage, masker: masker,
      config: { AppConfig(environment: $0, backupMode: $1, buildValues: [:]) },
      backend: { _ in backend }
    )
  }

  func testSignInConnectsAndIsRemembered() async throws {
    settings.set(\.environment, to: .staging)
    let session = session()
    try await session.signIn(username: "ada")

    XCTAssertEqual(session.signIn?.user, .sample)
    XCTAssertEqual(connection.credentials, [.apiKey("client-key-123456")])
    XCTAssertEqual(connection.setups.first?.hosts, .of(.staging))
    XCTAssertEqual(storage.saved?.environment, .staging)
    XCTAssertEqual(masker.mask("client-key-123456").hidden, "••••••••")
  }

  func testAFailedSignInLeavesNothingBehind() async {
    let session = session(FakeBackend(result: .failure(DemoBackendError.refused)))
    do {
      try await session.signIn(username: "ada")
      XCTFail("Expected an error")
    } catch {
      XCTAssertNil(session.signIn)
      XCTAssertNil(storage.saved)
      XCTAssertTrue(connection.credentials.isEmpty)
    }
  }

  /// The name is secret before anyone knows whether it exists.
  func testTheUsernameIsHiddenEvenWhenSignInFails() async {
    let session = session(FakeBackend(result: .failure(DemoBackendError.refused)))
    try? await session.signIn(username: "ada-lovelace")
    XCTAssertEqual(masker.mask("No user ada-lovelace").hidden, "No user ••••••••")
  }

  func testRestoreGoesBackToTheAccountsOwnEnvironment() throws {
    storage.saved = SavedSignIn(user: .sample, environment: .staging, backupMode: .selfManaged)
    let session = session()
    try session.restore()

    XCTAssertEqual(session.signIn?.user, .sample)
    XCTAssertEqual(settings.options.environment, .staging)
    XCTAssertEqual(settings.options.backupMode, .selfManaged)
  }

  /// `Portal` reads these options only when it is created.
  func testAPortalOptionReconnectsASignedInUser() async throws {
    let session = session()
    try session.setPortalOption(\.useEnclave, to: true)
    XCTAssertTrue(connection.setups.isEmpty, "Nobody is signed in")

    try await session.signIn(username: "ada")
    try session.setPortalOption(\.usePresignatures, to: true)
    XCTAssertEqual(connection.setups.map(\.options.usePresignatures), [false, true])
    XCTAssertEqual(connection.setups.last?.options.useEnclave, true)
    XCTAssertEqual(connection.credentials.last, .apiKey("client-key-123456"))
    XCTAssertEqual(session.signIn?.user, .sample)
  }

  func testSignOutForgetsTheUser() async throws {
    let session = session()
    try await session.signUp(username: "ada", isAccountAbstracted: false)
    session.signOut()

    XCTAssertNil(session.signIn)
    XCTAssertNil(storage.saved)
    XCTAssertEqual(connection.disconnects, 1)
  }

  /// Uses the real Keychain, which only answers an app that is signed.
  func testTheKeychainKeepsASignInUntilTheAppIsReinstalled() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let keychain = KeychainSignInStorage(defaults: defaults, service: "io.portalhq.example.sign-in.tests")
    let saved = SavedSignIn(user: .sample, environment: .staging, backupMode: .portalManaged)
    defer { keychain.clear() }

    XCTAssertNil(keychain.load())
    try keychain.save(saved)
    XCTAssertEqual(keychain.load()?.user, saved.user)
    XCTAssertEqual(keychain.load()?.backupMode, .portalManaged)

    defaults.removePersistentDomain(forName: suite)
    XCTAssertNil(keychain.load(), "A new install has no settings, so it starts signed out")
  }

  func testAUserIDCanBeANumberOrText() throws {
    for id in ["619692", #""619692""#] {
      let json = #"{ "clientApiKey": "k", "clientId": "c", "username": "u", "exchangeUserId": \#(id) }"#
      XCTAssertEqual(try JSONDecoder().decode(UserResult.self, from: Data(json.utf8)).exchangeUserId, "619692")
    }
  }
}
