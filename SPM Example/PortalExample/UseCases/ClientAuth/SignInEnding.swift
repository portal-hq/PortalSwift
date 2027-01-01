//
//  SignInEnding.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// What a way to sign in ended with.
struct SignInResult {
  let signedIn: Bool
  /// The sign-in goes on with `clientAuth.totp.verify`.
  let needsCode: Bool
  let endUserId: String
  var clientId: String?
  var ethereum: String?
}

/// Signs the app in and out with a session of Portal. Tests replace it with a fake.
@MainActor
protocol PortalSignIns {
  var isPortalUser: Bool { get }
  func signIn(with session: PortalSession) async throws -> PortalAccount
  func registerPortalUser(_ account: PortalAccount) async throws
  func signOutOfPortal() async throws
}

/// The account behind a session.
struct PortalAccount: Equatable {
  let clientID: String
  let isAccountAbstracted: Bool
  /// Empty when it has no wallet yet.
  let ethereum: String
  /// The demo backend keeps the backups, so it has to know the user.
  let needsRegistration: Bool
}

/// The end that every way to sign in shares: the app runs on the new session, or it still needs a
/// code.
struct SignInEnding {
  let flow: ClientAuthFlow
  let auth: ClientAuthCalls
  let accounts: PortalSignIns
  let wallet: WalletCalls

  func end(_ result: AuthResult, _ run: RunContext) async throws -> UseCaseOutput {
    switch result {
    case let .authenticated(result):
      return try await open(result.session, run)
    case let .totpRequired(result):
      await flow.needCode(.init(userJwt: result.userJwt, setupLink: result.totpLink))
      return UseCaseOutput(SignInResult(signedIn: false, needsCode: true, endUserId: result.endUserId))
    }
  }

  /// Once the session is open the user is signed in, whatever happens to the rest. So a problem
  /// there fails the use case, but doesn't stop it.
  func open(_ session: PortalSession, _ run: RunContext) async throws -> UseCaseOutput {
    let account = try await run.step("Open the account") { try await accounts.signIn(with: session) }
    await flow.end()

    var checks: [CheckResult] = []
    func attempt(_ name: String, _ work: () async throws -> Void) async throws {
      do {
        try await run.step(name, work)
        checks.append(CheckResult(name: name, passed: true, detail: ""))
      } catch let stopped as StoppedByUser {
        throw stopped
      } catch {
        checks.append(CheckResult(name: name, passed: false, detail: error.displayMessage))
      }
    }

    var ethereum = account.ethereum
    if account.needsRegistration {
      try await attempt("Tell the demo backend about the user") { try await accounts.registerPortalUser(account) }
    }
    if ethereum.isEmpty {
      try await attempt("Create a wallet if your settings say so") {
        if try await auth.methods().autoCreateWallet { ethereum = try await wallet.createWallet().ethereum }
      }
    }
    return UseCaseOutput(
      SignInResult(
        signedIn: true, needsCode: false, endUserId: session.endUserId, clientId: account.clientID,
        ethereum: ethereum.isEmpty ? nil : ethereum
      ),
      extraChecks: checks
    )
  }
}
