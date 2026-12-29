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
  private let auth = FakeClientAuth()
  private let log = FakeLog()
  private var settings: AppSettings!

  override func setUp() async throws {
    let store = try XCTUnwrap(UserDefaults(suiteName: suite))
    store.removePersistentDomain(forName: suite)
    settings = AppSettings(store: store, launch: LaunchOptions(values: [:]), firstLaunch: AppOptions())
  }

  private func session(_ backend: FakeBackend = FakeBackend()) -> SessionStore {
    SessionStore(
      settings: settings, connection: connection, storage: storage, portalAuth: auth, masker: masker, log: log,
      config: { AppConfig(environment: $0, backupMode: $1, buildValues: [:]) },
      backend: { _ in backend }
    )
  }

  func testSignInConnectsAndIsRemembered() async throws {
    settings.set(\.environment, to: .staging)
    let session = session()
    try await session.signIn(username: "ada")

    XCTAssertEqual(session.signIn?.name, "ada")
    XCTAssertEqual(session.signIn?.exchangeUserID, "42")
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

    XCTAssertEqual(session.signIn?.name, "ada")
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
    XCTAssertEqual(session.signIn?.name, "ada")
  }

  func testSignOutForgetsTheUser() async throws {
    let session = session()
    try await session.signUp(username: "ada", isAccountAbstracted: false)
    session.signOut()

    XCTAssertNil(session.signIn)
    XCTAssertNil(storage.saved)
    XCTAssertEqual(connection.disconnects, 1)
  }

  // MARK: - Signing in with Portal

  func testAPortalSessionTakesThePlaceOfAnAPIKey() async throws {
    settings.set(\.backupMode, to: .selfManaged)
    let session = session()
    let user = FakeSession()
    let account = try await session.signIn(with: user)

    XCTAssertEqual(connection.credentials, [.session(user)])
    XCTAssertTrue(session.isPortalUser)
    XCTAssertEqual(session.signIn?.clientID, "client")
    XCTAssertEqual(account, PortalAccount(clientID: "client", isAccountAbstracted: false, ethereum: "0x1", needsRegistration: true))
    XCTAssertEqual(masker.mask("Bearer-less session-token-123").hidden, "Bearer-less ••••••••")
    XCTAssertNil(storage.saved, "The SDK keeps the session itself")

    try await session.registerPortalUser(account)
    XCTAssertEqual(session.signIn?.exchangeUserID, "42 for user-1 with session-token-123")
  }

  /// Each backup mode has an auth environment of its own.
  func testKeysOfTheOtherBackupModeSignNobodyIn() async throws {
    settings.set(\.backupMode, to: .selfManaged)
    connection.isPortalManaged = true
    let session = session()
    do {
      _ = try await session.signIn(with: FakeSession())
      XCTFail("Expected an error")
    } catch {
      XCTAssertTrue(error is WrongAuthEnvironment)
      XCTAssertNil(session.signIn)
      XCTAssertEqual(connection.disconnects, 1)
    }
  }

  func testASavedSessionComesBackAtLaunch() async throws {
    settings.set(\.backupMode, to: .selfManaged)
    let session = session()
    await session.restorePortalUser()
    XCTAssertNil(session.signIn)

    auth.saved = FakeSession()
    await session.restorePortalUser()
    XCTAssertTrue(session.isPortalUser)
    for await user in session.$signIn.values where user?.exchangeUserID != nil {
      break
    }
  }

  /// Without a network the user stays signed in, and the log says what is missing.
  func testASavedSessionComesBackWithoutANetwork() async throws {
    auth.saved = FakeSession()
    connection.problem = URLError(.notConnectedToInternet)
    let session = session()
    await session.restorePortalUser()
    while log.lines.isEmpty {
      await Task.yield()
    }
    XCTAssertTrue(session.isPortalUser)
    XCTAssertTrue(log.texts[0].hasPrefix("Couldn't load the account."), log.texts[0])
  }

  func testSigningOutOfPortalEndsTheSession() async throws {
    settings.set(\.backupMode, to: .selfManaged)
    auth.saved = FakeSession()
    let session = session()
    _ = try await session.signIn(with: FakeSession())
    try await session.signOutOfPortal()
    XCTAssertNil(session.signIn)
    XCTAssertNil(auth.saved)
    XCTAssertEqual(connection.clearedSessions, 1)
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
