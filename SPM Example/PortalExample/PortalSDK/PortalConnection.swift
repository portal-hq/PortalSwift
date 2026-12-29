//
//  PortalConnection.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import FirebaseAuth
import FirebaseCore
import Foundation
import PortalSwift
import UIKit

/// The hosts and options `Portal` is created with.
struct PortalSetup {
  let hosts: PortalHosts
  let googleClientID: String
  let options: AppOptions
}

/// What the app shows about the wallet of the signed-in user.
struct WalletState {
  struct Address: Identifiable {
    /// The chain family, like `eip155`.
    let id: String
    /// The name people know it by.
    let name: String
    let value: String
  }

  /// False until the SDK has answered once, so "not known yet" never reads as "no wallet".
  var isLoaded = false
  /// Why the last load failed.
  var problem: Error?
  var addresses: [Address] = []
  var isOnDevice = false
  /// The names of the methods it can be recovered with.
  var backupMethods: [String] = []
  var isAccountAbstracted = false
}

/// What screens need to know about the wallet. Tests replace it with a fake.
@MainActor
protocol WalletStatus {
  var updates: Published<WalletState>.Publisher { get }
  func refreshWallet() async
}

/// Owns the one `Portal` object of the app: creates it at sign in, and drops it at sign out.
@MainActor
final class PortalConnection: ObservableObject, WalletStatus {
  @Published private(set) var wallet = WalletState()
  var updates: Published<WalletState>.Publisher { $wallet }

  /// Called when the backend no longer accepts the session, so the user has to sign in again.
  var onSessionInvalidated: () -> Void = {}
  /// Asked before every signature. `false` rejects it.
  var onSigningRequest: (SigningRequest) async -> Bool = { _ in true }

  private var current: Portal?
  /// When the current `Portal` was created. It reads the SDK options only then.
  private(set) var connectedAt = Date.distantFuture
  private var invalidation: PortalSessionInvalidationHandle?
  /// Where Google and passkey prompts appear. It doesn't exist yet when a saved session is
  /// restored at launch, so it is applied again once it does.
  private(set) weak var window: UIWindow?

  /// The `Portal` object of the signed-in user.
  func portal() throws -> Portal {
    guard let current else { throw NotSignedIn() }
    return current
  }

  func connect(with credential: PortalCredentialSource, setup: PortalSetup) throws {
    connectedAt = Date()
    let portal = try makePortal(credential, setup)
    try registerBackupMethods(on: portal, setup)
    answerSigningRequests(of: portal)

    invalidation?.cancel()
    invalidation = portal.onSessionInvalidated { [weak self, weak portal] in
      guard let self, let portal, self.current === portal else { return }
      self.onSessionInvalidated()
    }
    current = portal
    wallet = WalletState()
    showPrompts(in: window)
    Task { await refreshWallet() }
  }

  func disconnect() {
    invalidation?.cancel()
    invalidation = nil
    current = nil
    wallet = WalletState()
  }

  func client() async throws -> ClientResponse {
    guard let client = try await portal().client else { throw NoClient() }
    return client
  }

  // docs:start clearSession
  /// Ends the session of a user who signed in with Portal, and forgets it on this device. Create a
  /// new `Portal` after the next sign-in.
  func clearSession() async throws {
    try await portal().clearSession()
  }

  // docs:end clearSession

  func refreshWallet() async {
    guard let portal = current else { return }
    var latest = WalletState(isLoaded: true)
    do {
      // Read from the client, because `getAddresses` reads a copy on the phone that may not be
      // there yet right after sign in.
      if let client = try await portal.client {
        latest.isAccountAbstracted = client.isAccountAbstracted
        latest.addresses = client.metadata.namespaces.addresses
      }
      latest.isOnDevice = try await portal.isWalletOnDevice()
      latest.backupMethods = try await portal.availableRecoveryMethods().map(\.title)
    } catch {
      latest.problem = error
    }
    // The user may have signed out while this was loading.
    guard portal === current else { return }
    wallet = latest
  }

  /// Tells the SDK which window its prompts belong to.
  func showPrompts(in window: UIWindow?) {
    self.window = window
    guard let portal = current, let window else { return }
    try? portal.setPasskeyAuthenticationAnchor(window)
    if let viewController = window.rootViewController {
      try? portal.setGDriveView(viewController)
    }
  }

  // MARK: - Setting up Portal

  private func makePortal(_ credential: PortalCredentialSource, _ setup: PortalSetup) throws -> Portal {
    let flags = FeatureFlags(
      isMultiBackupEnabled: true,
      useEnclaveMPCApi: setup.options.useEnclave,
      usePresignatures: setup.options.usePresignatures,
      usePreGeneratedWallet: setup.options.usePreGeneratedWallet
    )
    let hosts = setup.hosts

    switch credential {
    case let .apiKey(key):
      return try Portal(key, featureFlags: flags, apiHost: hosts.api, mpcHost: hosts.mpc, enclaveMPCHost: hosts.enclave)
    case let .session(session):
      return try Portal(credentials: session, featureFlags: flags, apiHost: hosts.api, mpcHost: hosts.mpc, enclaveMPCHost: hosts.enclave)
    }
  }

  private func registerBackupMethods(on portal: Portal, _ setup: PortalSetup) throws {
    let hosts = setup.hosts
    try portal.setPasskeyConfiguration(relyingParty: hosts.relyingParty, webAuthnHost: hosts.webAuthn)
    if #available(iOS 18.4, *) {
      portal.registerBackupMethod(.PasskeyPrf, withStorage: PasskeyPrfStorage(relyingParty: hosts.relyingParty))
    }
    if !setup.googleClientID.isEmpty {
      try portal.setGDriveConfiguration(clientId: setup.googleClientID, backupOption: setup.options.googleDriveFolder.inSDK)
    }
    if FirebaseApp.app() != nil {
      portal.registerBackupMethod(.Firebase, withStorage: FirebaseStorage(
        getToken: { try await Auth.auth().currentUser?.getIDToken(forcingRefresh: true) },
        tbsHost: hosts.webAuthn
      ))
    }
  }

  /// The SDK asks before each signature, and waits until one of the two answers is sent.
  private func answerSigningRequests(of portal: Portal) {
    // docs:start approve-signing
    portal.on(event: Events.PortalSigningRequested) { [weak self, weak portal] data in
      guard let request = data as? PortalProviderRequestWithId else { return }
      Task { @MainActor in
        guard let self, let portal else { return }
        if await self.onSigningRequest(SigningRequest(request)) {
          portal.emit(Events.PortalSigningApproved, data: request)
        } else {
          // A rejection has another type than the request. The request itself would never end the call.
          let rejection = ETHRequestPayload(method: request.method.rawValue, params: [], id: request.id)
          portal.emit(Events.PortalSigningRejected, data: rejection)
        }
      }
    }
    // docs:end approve-signing
  }
}

extension ClientResponseMetadataNamespaces {
  /// Every address this user has. Bitcoin has one per network, and a family without a wallet has
  /// empty text.
  var addresses: [WalletState.Address] {
    let bitcoin = bip122?.bitcoin?.p2wpkh
    let all = [
      ("eip155", "EVM", eip155?.address),
      ("solana", "Solana", solana?.address),
      ("bip122.mainnet", "Bitcoin mainnet", bitcoin?.mainnet),
      ("bip122.testnet", "Bitcoin testnet", bitcoin?.testnet),
      ("stellar", "Stellar", stellar?.address),
      ("tron", "Tron", tron?.address),
      ("xrpl", "XRPL", xrpl?.address)
    ]
    return all.compactMap { id, name, address in
      guard let address, !address.isEmpty else { return nil }
      return WalletState.Address(id: id, name: name, value: address)
    }
  }
}

extension GoogleDriveFolder {
  var inSDK: GDriveBackupOption {
    switch self {
    case .appData: return .appDataFolder
    case .appDataWithFallback: return .appDataFolderWithFallback
    case .visible: return .gdriveFolder(folderName: "_PORTAL_MPC_DO_NOT_DELETE_")
    }
  }
}

extension BackupMethods {
  var title: String {
    switch self {
    case .GoogleDrive: return "Google Drive"
    case .iCloud: return "iCloud"
    case .local: return "Local"
    case .Password: return "Password"
    case .Passkey: return "Passkey"
    case .PasskeyPrf: return "Passkey PRF"
    case .Firebase: return "Firebase"
    case .Unknown: return "Unknown"
    @unknown default: return "Unknown"
    }
  }
}

struct NoClient: LocalizedError {
  var errorDescription: String? { "Portal didn't return this user's client" }
}

struct NotSignedIn: LocalizedError {
  var errorDescription: String? { "Sign in first" }
}
