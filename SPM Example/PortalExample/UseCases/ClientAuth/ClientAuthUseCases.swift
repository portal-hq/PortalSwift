//
//  ClientAuthUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Every use case of Portal's own sign-in.
@MainActor
func clientAuthUseCases(
  auth: ClientAuthCalls,
  flow: ClientAuthFlow,
  accounts: PortalSignIns,
  wallet: WalletCalls,
  redirectURL: @escaping @MainActor () -> String,
  openBrowser: @escaping @MainActor (URL) async -> Bool
) -> [UseCase] {
  let ending = SignInEnding(flow: flow, auth: auth, accounts: accounts, wallet: wallet)
  func redirect(_ id: String) -> CompleteRedirect { CompleteRedirect(id: id, auth: auth, flow: flow, ending: ending) }
  func signIn(_ id: String, _ provider: SignInProvider) -> SignInWithProvider {
    SignInWithProvider(id: id, provider: provider, auth: auth, redirect: redirect(id), openBrowser: openBrowser)
  }

  return [
    SingleCall("clientAuth.getMethods") { run in
      let methods = try await run.step("Load the sign-in methods") { try await auth.methods() }
      return SignInMethods(allowedAuthMethods: methods.allowedAuthMethods.map(\.rawValue), autoCreateWallet: methods.autoCreateWallet)
    },
    SingleCall("clientAuth.sendMagicLink") { run in
      let email = try run.input("email")
      try await run.step("Send the magic link") { try await auth.sendMagicLink(to: email) }
      return ["sentTo": email]
    },
    redirect("clientAuth.confirmMagicLink"),
    signIn("clientAuth.google", .google),
    signIn("clientAuth.apple", .apple),
    redirect("clientAuth.completeRedirect"),
    UnsolicitedRedirect(auth: auth, redirectURL: redirectURL),
    SingleCall("clientAuth.cancelSignIn") { run in
      try await run.step("Cancel the sign-in") { try await auth.forgetSession() }
      return ["cancelled": true]
    },
    SingleCall("clientAuth.totp.generate") { try generateTotpCode($0.input("secret")) },
    VerifyTotp(auth: auth, ending: ending),
    RestoreSession(auth: auth, accounts: accounts),
    ClearSession(auth: auth, accounts: accounts)
  ]
}

struct SignInMethods {
  let allowedAuthMethods: [String]
  let autoCreateWallet: Bool
}

/// Opens the app with a redirect that nobody asked for, as an attacker could. It has to sign
/// nobody in.
struct UnsolicitedRedirect: UseCase {
  struct Refusal { let refusedBy: String }

  let id = "clientAuth.unsolicitedRedirect"
  let auth: ClientAuthCalls
  let redirectURL: @MainActor () -> String

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let address = await redirectURL()
    let link = address + (address.contains("?") ? "&" : "?") + "token=nobody-asked-for-this&login_type=GOOGLE"
    guard case let .oauth(redirect) = try await run.step("Read the link", { try await auth.read(link) }) else { throw NotASignInLink() }

    return try await run.step("Try to sign in with it") {
      do {
        _ = try await auth.complete(redirect)
      } catch PortalAuthError.oauthFlowNotStarted {
        return UseCaseOutput(Refusal(refusedBy: "The SDK, before any request"))
      } catch PortalRequestsError.unauthorized {
        return UseCaseOutput(Refusal(refusedBy: "Portal"))
      }
      throw UnsolicitedRedirectAccepted()
    }
  }
}

struct UnsolicitedRedirectAccepted: LocalizedError {
  var errorDescription: String? { "A redirect that nobody asked for signed someone in" }
}

/// Without a code it makes one itself, which only a test app should do: two factors on one device
/// are one factor.
struct VerifyTotp: UseCase {
  let id = "clientAuth.totp.verify"
  let auth: ClientAuthCalls
  let ending: SignInEnding

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    guard let step = await ending.flow.codeStep else { throw NoCodeNeeded() }
    let code: String
    if let typed = try? run.input("code") {
      code = typed
    } else if let link = step.setupLink {
      code = try generateTotpCode(link).code
    } else {
      throw MissingInput(name: "code")
    }
    let session = try await run.step("Verify the code") { try await auth.verify(code: code, userJwt: step.userJwt) }
    return try await ending.open(session, run)
  }
}

/// Reads the session that the SDK saved. There has to be one exactly when the app is signed in
/// with Portal.
struct RestoreSession: UseCase {
  struct Saved {
    let found: Bool
    let endUserId: String?
  }

  let id = "clientAuth.restoreSession"
  let auth: ClientAuthCalls
  let accounts: PortalSignIns

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let session = try await run.step("Look for a saved session") { try await auth.savedSession() }
    let isExpected = await accounts.isPortalUser
    return UseCaseOutput(Saved(found: session != nil, endUserId: session?.endUserId), extraChecks: [
      CheckResult(
        name: "Matches the app's sign-in",
        passed: (session != nil) == isExpected,
        detail: isExpected ? "The app is signed in with Portal" : "The app isn't signed in with Portal"
      )
    ])
  }
}

struct NoCodeNeeded: LocalizedError {
  var errorDescription: String? { "No sign-in is waiting for a code. Sign in with Portal first" }
}

struct ClearSession: UseCase {
  let id = "clientAuth.clearSession"
  let auth: ClientAuthCalls
  let accounts: PortalSignIns

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    try await run.step("Sign out of Portal") { try await accounts.signOutOfPortal() }
    let left = try await run.step("Look for a saved session") { try await auth.savedSession() }
    return UseCaseOutput(RestoreSession.Saved(found: left != nil, endUserId: nil))
  }
}
