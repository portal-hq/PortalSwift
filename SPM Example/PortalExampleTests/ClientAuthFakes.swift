//
//  ClientAuthFakes.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

import Foundation
@testable import PortalExample
import PortalSwift

final class FakeSession: PortalSession, @unchecked Sendable {
  let endUserId = "user-1"
  func getToken() throws -> String { "session-token-123" }
  func invalidate() throws {}
}

/// Portal's sign-in without a server. It reads links with the SDK, because only the SDK can.
final class FakeClientAuth: ClientAuthCalls, @unchecked Sendable {
  static let redirectURL = "portalexample://auth"
  static let magicLink = "\(redirectURL)?token=link-1&authMethod=EMAIL_MAGIC_LINK"
  static let googleRedirect = "\(redirectURL)?token=oauth-1&login_type=GOOGLE"
  static let setupLink = "otpauth://totp/Portal?secret=JBSWY3DPEHPK3PXP"

  let calls: Calls
  var result: AuthResult = .authenticated(.init(session: FakeSession(), clientId: "client", isAccountAbstracted: false))
  var problem: Error?
  var autoCreateWallet = true
  var saved: PortalSession?

  init(calls: Calls = Calls()) {
    self.calls = calls
  }

  private func answer<Value>(_ call: String, _ value: Value) throws -> Value {
    calls.names.append(call)
    if let problem { throw problem }
    return value
  }

  func methods() async throws -> AuthMethodsResult { .init(allowedAuthMethods: [.google], autoCreateWallet: autoCreateWallet) }
  func sendMagicLink(to email: String) async throws { try answer("send to \(email)", ()) }
  func read(_ link: String) async throws -> AuthRedirect? {
    try PortalAuth(authEnvironmentId: "environment", redirectUrl: Self.redirectURL).parseRedirect(link)
  }

  func email(of _: AuthRedirect.MagicLink) async throws -> String {
    calls.names.append("whose link")
    return "ada@example.com"
  }

  func confirm(_: AuthRedirect.MagicLink) async throws -> AuthResult { try answer("confirm", result) }
  func signIn(with provider: SignInProvider) async throws -> AuthResult { try answer(provider.rawValue, result) }
  func page(of provider: SignInProvider) async throws -> URL {
    try answer("page of \(provider.rawValue)", URL(string: "https://sign-in.example")!)
  }

  func complete(_: AuthRedirect.OAuth) async throws -> AuthResult { try answer("complete", result) }
  func verify(code: String, userJwt: String) async throws -> PortalSession { try answer("verify \(code.count) digits for \(userJwt)", FakeSession()) }
  func savedSession() async throws -> PortalSession? { saved }
  func forgetSession() async throws {
    calls.names.append("forget")
    saved = nil
  }
}

@MainActor
final class FakeSignIns: PortalSignIns {
  let calls: Calls
  var isPortalUser = false
  var account = PortalAccount(clientID: "client", isAccountAbstracted: false, ethereum: "0x1", needsRegistration: false)
  var registrationProblem: Error?

  init(calls: Calls) {
    self.calls = calls
  }

  func signIn(with _: PortalSession) async throws -> PortalAccount {
    calls.names.append("sign in")
    isPortalUser = true
    return account
  }

  func registerPortalUser(_: PortalAccount) async throws {
    calls.names.append("register")
    if let registrationProblem { throw registrationProblem }
  }

  func signOutOfPortal() async throws {
    calls.names.append("sign out")
    isPortalUser = false
  }
}
