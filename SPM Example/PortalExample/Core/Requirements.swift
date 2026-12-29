//
//  Requirements.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// What the app knows about the current user and device. Requirements are checked against it.
struct AppState: Equatable {
  enum Account: String { case none, demoUser, clientAuth }

  var account = Account.none
  /// True while the wallet of a signed-in user hasn't loaded, so nothing is decided too early.
  var isLoading = false
  /// Why the wallet couldn't be loaded.
  var walletProblem: String?
  var isAccountAbstracted = false
  var hasWallet = false
  var isWalletOnDevice = false
  /// The methods it can be recovered with, by name.
  var backupMethods: [String] = []
  /// False when the build has no Firebase file.
  var isFirebaseSetUp = true
  /// False when the build has no keys for signing in with Portal.
  var isClientAuthSetUp = true
  var osMajorVersion = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
}

/// The current `AppState`, for everything that has to follow it.
@MainActor
final class AppStateStore: ObservableObject {
  @Published var state: AppState

  init(_ state: AppState = AppState()) {
    self.state = state
  }
}

/// Something a use case needs before it can run.
enum Requirement: Equatable {
  case signedIn, signedOut, demoUser, clientAuthSession
  case wallet, walletOnDevice
  case abstractedAccount, normalAccount
  case osVersion(Int)
  case backup(method: String)
  case firebase, clientAuth
  /// Needs that only a run can settle: funds, someone who approved this wallet, or a prepared test
  /// user.
  case funds(chainID: String), delegation, role(String)

  enum Status: Equatable {
    case met
    case unmet(reason: String)
    /// Can't be told in advance. The use case may run, and reports the problem if there is one.
    case unknown
  }

  var title: String {
    switch self {
    case .signedIn: return "Signed in"
    case .signedOut: return "Signed out"
    case .demoUser: return "Demo user"
    case .clientAuthSession: return "Portal sign-in"
    case .wallet: return "Wallet"
    case .walletOnDevice: return "Wallet on device"
    case .abstractedAccount: return "Smart account"
    case .normalAccount: return "Normal account"
    case let .osVersion(version): return "iOS \(version)"
    case let .backup(method): return "\(Self.name(ofMethod: method)) backup"
    case .firebase: return "Firebase"
    case .clientAuth: return "Portal sign-in set up"
    case .funds: return "Funds"
    case .delegation: return "Approved by the owner"
    case let .role(role): return "\(role.capitalized) user"
    }
  }

  /// The method as people know it. The catalog writes it in one word.
  private static func name(ofMethod method: String) -> String {
    ["icloud": "iCloud", "googleDrive": "Google Drive", "passkeyPrf": "Passkey PRF"][method] ?? method.asLabel
  }

  var isFunds: Bool {
    if case .funds = self { return true }
    return false
  }

  func status(in state: AppState) -> Status {
    func met(_ condition: Bool, else reason: String) -> Status {
      condition ? .met : .unmet(reason: reason)
    }
    let noWallet = state.walletProblem == nil ? "Needs a wallet" : "Couldn't load the wallet"

    switch self {
    case .signedIn: return met(state.account != .none, else: "Needs sign in")
    case .signedOut: return met(state.account == .none, else: "Sign out first")
    case .demoUser: return met(state.account == .demoUser, else: "Needs a demo user")
    case .clientAuthSession: return met(state.account == .clientAuth, else: "Needs a Portal sign-in")
    case .wallet: return met(state.hasWallet, else: noWallet)
    case .walletOnDevice: return met(state.isWalletOnDevice, else: state.hasWallet ? "Needs recovery" : noWallet)
    case .abstractedAccount: return met(state.isAccountAbstracted, else: "Needs a smart account")
    case .normalAccount: return met(!state.isAccountAbstracted, else: "Needs a normal account")
    case let .osVersion(version): return met(state.osMajorVersion >= version, else: "Needs iOS \(version)")
    case let .backup(method):
      let hasBackup = state.backupMethods.contains { $0.filter { $0 != " " }.caseInsensitiveCompare(method) == .orderedSame }
      return met(hasBackup, else: state.hasWallet ? "Needs a backup with \(Self.name(ofMethod: method))" : noWallet)
    case .firebase: return met(state.isFirebaseSetUp, else: "Firebase isn't set up")
    case .clientAuth: return met(state.isClientAuthSetUp, else: "Portal sign-in isn't set up")
    case .funds, .delegation, .role: return .unknown
    }
  }
}

extension Requirement: Decodable {
  /// Reads the catalog's spelling, like `signedIn` or `funds:eip155:10143`. A name it doesn't
  /// know is an error, so a typo in the catalog can't pass unseen.
  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let text = try container.decode(String.self)
    let parts = text.split(separator: ":", maxSplits: 1).map(String.init)

    switch (parts.first ?? "", parts.count > 1 ? parts[1] : nil) {
    case ("signedIn", nil): self = .signedIn
    case ("signedOut", nil): self = .signedOut
    case ("demoUser", nil): self = .demoUser
    case ("clientAuthSession", nil): self = .clientAuthSession
    case ("wallet", nil): self = .wallet
    case ("walletOnDevice", nil): self = .walletOnDevice
    case ("aaClient", nil): self = .abstractedAccount
    case ("nonAaClient", nil): self = .normalAccount
    case ("firebase", nil): self = .firebase
    case ("clientAuth", nil): self = .clientAuth
    case let ("backup", method?): self = .backup(method: method)
    case ("delegation", nil): self = .delegation
    case let ("funds", chainID?): self = .funds(chainID: chainID)
    case let ("role", role?): self = .role(role)
    case let ("os", version?) where Int(version) != nil: self = .osVersion(Int(version) ?? 0)
    default: throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown requirement: \(text)")
    }
  }
}

extension CatalogEntry {
  /// Why the use case can't run right now, or `nil` when it can.
  func lockReason(in state: AppState) -> String? {
    switch platforms {
    case .later: return "Not available yet"
    case .never: return "Not available on iOS"
    case .available: break
    }
    for requirement in requires {
      if case let .unmet(reason) = requirement.status(in: state) {
        return state.isLoading ? "Loading the wallet" : reason
      }
    }
    return nil
  }

  /// Why it can't run yet: a value that another use case gives is missing.
  func missingResult(in inputs: [String: String]) -> String? {
    self.inputs.lazy.compactMap { input in
      guard let source = input.from, (inputs[input.name] ?? "").isEmpty else { return nil }
      return "Run \(source.useCase) first, or enter a value for \(input.title)"
    }.first
  }
}
