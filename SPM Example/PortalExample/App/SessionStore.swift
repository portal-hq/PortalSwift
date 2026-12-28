//
//  SessionStore.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// The signed-in demo user, and the settings the account belongs to.
struct SavedSignIn: Codable, Equatable {
  let user: UserResult
  let environment: PortalEnvironment
  let backupMode: BackupMode
}

/// Signs a demo user in and out, and remembers them between launches.
@MainActor
final class SessionStore: ObservableObject {
  @Published private(set) var signIn: SavedSignIn?

  private let settings: AppSettings
  private let connection: PortalConnecting
  private let storage: SignInStorage
  private let masker: Masker
  private let config: (PortalEnvironment, BackupMode) -> AppConfig
  private let backend: (AppConfig) -> DemoBackend

  init(
    settings: AppSettings,
    connection: PortalConnecting,
    storage: SignInStorage,
    masker: Masker,
    config: @escaping (PortalEnvironment, BackupMode) -> AppConfig,
    backend: @escaping (AppConfig) -> DemoBackend
  ) {
    self.settings = settings
    self.connection = connection
    self.storage = storage
    self.masker = masker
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
    storage.clear()
    connection.disconnect()
    signIn = nil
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

  /// Signs the last user back in. The account belongs to its own environment and backup mode, so
  /// those win over the current choice.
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

  private func connect(_ new: SavedSignIn) throws {
    masker.add(secret: new.user.clientApiKey)
    masker.add(secret: new.user.username)
    settings.set(\.environment, to: new.environment)
    settings.set(\.backupMode, to: new.backupMode)

    let config = config(new.environment, new.backupMode)
    let setup = PortalSetup(hosts: config.hosts, googleClientID: config.googleClientID, options: settings.options)
    try connection.connect(with: .apiKey(new.user.clientApiKey), setup: setup)
    signIn = new
  }
}

/// The part of `PortalConnection` that signing in needs. Tests replace it with a fake.
@MainActor
protocol PortalConnecting {
  func connect(with credential: PortalCredentialSource, setup: PortalSetup) throws
  func disconnect()
}

extension PortalConnection: PortalConnecting {}
