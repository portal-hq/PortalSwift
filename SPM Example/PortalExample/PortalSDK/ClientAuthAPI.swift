//
//  ClientAuthAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift
import UIKit

/// Signs users in with Portal itself instead of your own server. It ends with a session, and
/// `Portal` takes that session in place of a client API key.
protocol ClientAuthCalls {
  func methods() async throws -> AuthMethodsResult
  func sendMagicLink(to email: String) async throws
  /// What a link that opened the app is. `nil` when it has nothing to do with signing in.
  func read(_ link: String) async throws -> AuthRedirect?
  func email(of link: AuthRedirect.MagicLink) async throws -> String
  func confirm(_ link: AuthRedirect.MagicLink) async throws -> AuthResult
  func signIn(with provider: SignInProvider) async throws -> AuthResult
  func page(of provider: SignInProvider) async throws -> URL
  func complete(_ redirect: AuthRedirect.OAuth) async throws -> AuthResult
  func verify(code: String, userJwt: String) async throws -> PortalSession
  func savedSession() async throws -> PortalSession?
  func forgetSession() async throws
}

enum SignInProvider: String {
  case google = "Google", apple = "Apple"
}

struct ClientAuthAPI: ClientAuthCalls {
  let source: PortalAuthSource
  /// Where the sign-in page of Google or Apple opens.
  let window: @MainActor () -> UIWindow?

  // docs:start clientAuthMethods
  /// Which ways to sign in are turned on for your auth environment.
  func methods() async throws -> AuthMethodsResult {
    try await source.auth().getMethods()
  }

  // docs:end clientAuthMethods

  // docs:start clientAuthMagicLink
  /// Emails a sign-in link. The link opens your app, which then calls `read`.
  func sendMagicLink(to email: String) async throws {
    try await source.auth().sendMagicLink(email)
  }

  /// Show this address and ask "Is this you?" before you confirm the link. Anyone can send your
  /// user a link that signs in to another account.
  func email(of link: AuthRedirect.MagicLink) async throws -> String {
    try await source.auth().getMagicLinkDetails(link.token).email
  }

  func confirm(_ link: AuthRedirect.MagicLink) async throws -> AuthResult {
    try await source.auth().confirmMagicLink(link.token)
  }

  // docs:end clientAuthMagicLink

  func read(_ link: String) async throws -> AuthRedirect? {
    try await source.auth().parseRedirect(link)
  }

  // docs:start clientAuthProviders
  /// Opens the sign-in page over the app and ends when the user is done. The redirect never
  /// leaves that page.
  func signIn(with provider: SignInProvider) async throws -> AuthResult {
    let auth = try await source.auth()
    guard let window = await window() else { throw NoWindow() }
    auth.setAuthPresentationAnchor(window)
    switch provider {
    case .google: return try await auth.signInWithGoogle()
    case .apple: return try await auth.signInWithApple()
    }
  }

  // docs:end clientAuthProviders

  // docs:start clientAuthExternalBrowser
  /// The sign-in page, for an app that opens it in the browser itself. The browser then opens your
  /// app with a redirect, which goes to `read` and `complete`.
  func page(of provider: SignInProvider) async throws -> URL {
    let auth = try await source.auth()
    let address: String
    switch provider {
    case .google: address = try await auth.loginWithGoogle().authorizeUrl
    case .apple: address = try await auth.loginWithApple().authorizeUrl
    }
    // The address comes from the network, and another scheme would open some other app.
    guard let page = URL(string: address), ["https", "http"].contains(page.scheme?.lowercased()) else { throw NotAWebPage() }
    return page
  }

  /// Works only for the sign-in that this device started, so a redirect that someone else made
  /// signs nobody in.
  func complete(_ redirect: AuthRedirect.OAuth) async throws -> AuthResult {
    try await source.auth().completeOAuthLogin(redirect)
  }

  // docs:end clientAuthExternalBrowser

  // docs:start clientAuthTotp
  /// The second factor. `userJwt` comes with the result that asked for the code.
  func verify(code: String, userJwt: String) async throws -> PortalSession {
    try await source.auth().verifyTotp(code, userJwt: userJwt).session
  }

  // docs:end clientAuthTotp

  // docs:start clientAuthSession
  /// The session of the last launch. Call it before you show your sign-in screen.
  func savedSession() async throws -> PortalSession? {
    try await source.auth().restoreSession()
  }

  /// Forgets the saved session, and cancels a sign-in with Google or Apple that is still going on.
  func forgetSession() async throws {
    try await source.auth().clearPersistedSession()
  }
  // docs:end clientAuthSession
}

struct NoWindow: LocalizedError {
  var errorDescription: String? { "There is no window to show the sign-in page in" }
}

struct NotAWebPage: LocalizedError {
  var errorDescription: String? { "The sign-in page has an address that isn't a web page" }
}
