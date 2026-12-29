//
//  SessionStore.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Whoever is signed in, and the settings the account belongs to.
struct SignedInUser: Equatable {
  let credential: PortalCredentialSource
  /// `nil` until the client of a Portal user has loaded.
  var clientID: String?
  /// The username of a demo user, or the ID that Portal gives a user it signed in.
  let name: String
  /// The user's ID on the demo backend. `nil` when it doesn't know them.
  var exchangeUserID: String?
  let environment: PortalEnvironment
  let backupMode: BackupMode

  /// Signed in with Portal itself, not with the demo backend.
  var isPortalUser: Bool {
    if case .session = credential { return true }
    return false
  }
}

/// A demo user as they are kept between launches. The SDK keeps the session of a Portal user.
struct SavedSignIn: Codable, Equatable {
  let user: UserResult
  let environment: PortalEnvironment
  let backupMode: BackupMode
}

/// Signs users in and out, and remembers them between launches.
@MainActor
final class SessionStore: ObservableObject {
  @Published private(set) var signIn: SignedInUser?

  private let settings: AppSettings
  private let connection: PortalConnecting
  private let storage: SignInStorage
  private let portalAuth: ClientAuthCalls
  private let masker: Masker
  private let log: AppLog
  private let config: (PortalEnvironment, BackupMode) -> AppConfig
  private let backend: (AppConfig) -> DemoBackend

  init(
    settings: AppSettings,
    connection: PortalConnecting,
    storage: SignInStorage,
    portalAuth: ClientAuthCalls,
    masker: Masker,
    log: AppLog,
    config: @escaping (PortalEnvironment, BackupMode) -> AppConfig,
    backend: @escaping (AppConfig) -> DemoBackend
  ) {
    self.settings = settings
    self.connection = connection
    self.storage = storage
    self.portalAuth = portalAuth
    self.masker = masker
    self.log = log
    self.config = config
    self.backend = backend
  }

  func signUp(username: String, isAccountAbstracted: Bool) async throws {
    try await start(username) { try await $0.signUp(username: username, isAccountAbstracted: isAccountAbstracted) }
  }

  func signIn(username: String) async throws {
    try await start(username) { try await $0.signIn(username: username) }
  }

  /// Leaves the wallet on the device, so signing in again finds it.
  func signOut() {
    let credential = signIn?.credential
    storage.clear()
    connection.disconnect()
    signIn = nil
    guard case let .session(session) = credential else { return }
    do {
      try session.invalidate()
    } catch {
      log.write(.error, .app, "Couldn't forget the session. \(error.displayType): \(error.displayMessage)")
    }
  }

  /// Changes an option that `Portal` reads only when it is created. A signed-in user gets a new
  /// `Portal`, so the change counts at once.
  func setPortalOption<Value>(_ option: WritableKeyPath<AppOptions, Value>, to value: Value) throws {
    settings.set(option, to: value)
    if let signIn { try connect(signIn) }
  }

  /// The debug lines are part of it: they are the only proof that an option took effect.
  func useSDKOptions(_ choice: Journey.Settings?) {
    settings.useForNow(choice.map { choice in { options in
      options.useEnclave = choice.enclave
      options.usePresignatures = choice.presignatures
      options.usePreGeneratedWallet = choice.preGeneratedWallet
      options.logLevel = .debug
    } })
  }

  /// Signs the last demo user back in. The account belongs to its own environment and backup mode,
  /// so those win over the current choice.
  func restore() throws {
    guard let saved = storage.load() else { return }
    try connect(saved)
  }

  private func start(_ username: String, _ request: (DemoBackend) async throws -> UserResult) async throws {
    masker.add(secret: username)
    let options = settings.options
    let user = try await request(backend(config(options.environment, options.backupMode)))
    let new = SavedSignIn(user: user, environment: options.environment, backupMode: options.backupMode)
    try connect(new)
    try storage.save(new)
  }

  private func connect(_ saved: SavedSignIn) throws {
    masker.add(secret: saved.user.clientApiKey)
    masker.add(secret: saved.user.username)
    try connect(SignedInUser(
      credential: .apiKey(saved.user.clientApiKey), clientID: saved.user.clientId, name: saved.user.username,
      exchangeUserID: saved.user.exchangeUserId, environment: saved.environment, backupMode: saved.backupMode
    ))
  }

  private func connect(_ new: SignedInUser) throws {
    settings.set(\.environment, to: new.environment)
    settings.set(\.backupMode, to: new.backupMode)

    let config = config(new.environment, new.backupMode)
    let setup = PortalSetup(hosts: config.hosts, googleClientID: config.googleClientID, options: settings.options)
    try connection.connect(with: new.credential, setup: setup)
    signIn = new
  }
}

// MARK: - Signing in with Portal

extension SessionStore: PortalSignIns {
  var isPortalUser: Bool { signIn?.isPortalUser == true }

  /// The session is used at once. Reading the client is the first call it makes, so a session that
  /// doesn't work signs nobody in.
  func signIn(with session: PortalSession) async throws -> PortalAccount {
    try connect(session)
    do {
      return try await loadAccount()
    } catch {
      signOut()
      throw error
    }
  }

  /// The demo backend keeps the cipher texts of self-managed backups, so it has to know the user.
  func registerPortalUser(_ account: PortalAccount) async throws {
    guard let user = signIn, case let .session(session) = user.credential else { throw NotSignedIn() }
    let id = try await backend(config(user.environment, user.backupMode)).register(
      .init(clientId: account.clientID, username: user.name, isAccountAbstracted: account.isAccountAbstracted),
      session: session.getToken()
    )
    // They may have signed out while this was loading.
    if signIn?.credential == user.credential { signIn?.exchangeUserID = id }
  }

  func signOutOfPortal() async throws {
    try await connection.clearSession()
    try await portalAuth.forgetSession()
    signOut()
  }

  /// Forgets a session of an earlier launch, before anyone is signed in.
  func forgetSavedSession() async {
    do { try await portalAuth.forgetSession() } catch { reportAuthProblem("Couldn't forget the saved session", error) }
  }

  /// Signs the last Portal user back in, if the SDK still has their session.
  func restorePortalUser() async {
    do {
      guard let session = try await portalAuth.savedSession(), signIn == nil else { return }
      try connect(session)
    } catch {
      return reportAuthProblem("Couldn't restore the session", error)
    }
    // Only backups need the rest, so the app doesn't wait for it.
    Task {
      do {
        let account = try await loadAccount()
        if account.needsRegistration { try await registerPortalUser(account) }
      } catch {
        reportAuthProblem("Couldn't load the account", error)
      }
    }
  }

  private func connect(_ session: PortalSession) throws {
    try masker.add(secret: session.getToken())
    masker.add(secret: session.endUserId)
    try connect(SignedInUser(
      credential: .session(session), name: session.endUserId,
      environment: settings.options.environment, backupMode: settings.options.backupMode
    ))
  }

  /// Each backup mode has its own auth environment, so another mode means that the keys are mixed up.
  private func loadAccount() async throws -> PortalAccount {
    let client = try await connection.client()
    let isPortalManaged = client.environment?.backupWithPortalEnabled ?? false
    guard isPortalManaged == (settings.options.backupMode == .portalManaged) else {
      throw WrongAuthEnvironment(isPortalManaged: isPortalManaged)
    }
    signIn?.clientID = client.id
    return PortalAccount(
      clientID: client.id, isAccountAbstracted: client.isAccountAbstracted,
      ethereum: client.metadata.namespaces.eip155?.address ?? "", needsRegistration: !isPortalManaged
    )
  }

  /// A build without the keys has nobody to restore, which is no problem.
  private func reportAuthProblem(_ what: String, _ error: Error) {
    guard !(error is ClientAuthNotSetUp) else { return }
    log.write(.error, .app, "\(what). \(error.displayType): \(error.displayMessage)")
  }
}

struct WrongAuthEnvironment: LocalizedError {
  let isPortalManaged: Bool
  var errorDescription: String? {
    "This auth environment has \(isPortalManaged ? "Portal-managed" : "self-managed") backups, and the app is set to the other mode. "
      + "Check the auth environment IDs in Secrets.xcconfig"
  }
}

/// The part of `PortalConnection` that signing in needs. Tests replace it with a fake.
@MainActor
protocol PortalConnecting {
  func connect(with credential: PortalCredentialSource, setup: PortalSetup) throws
  func disconnect()
  func client() async throws -> ClientResponse
  func clearSession() async throws
}

extension PortalConnection: PortalConnecting {}
