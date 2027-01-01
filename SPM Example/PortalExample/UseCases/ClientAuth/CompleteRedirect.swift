//
//  CompleteRedirect.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Finishes a sign-in with the link that opened the app. Without a link it waits for one.
struct CompleteRedirect: UseCase {
  let id: String
  let auth: ClientAuthCalls
  let flow: ClientAuthFlow
  let ending: SignInEnding

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    if let pasted = try? run.input("redirectUrl") { return try await complete(pasted, run) }
    return try await complete(run.wait("Wait for the link") { try await flow.nextLink() }, run)
  }

  func complete(_ link: String, _ run: RunContext) async throws -> UseCaseOutput {
    switch try await run.step("Read the link", { try await auth.read(link) }) {
    case nil:
      throw NotASignInLink()
    case .failed:
      // The reason in the link can be anyone's text, so it isn't shown.
      throw SignInNotCompleted()
    case let .oauth(redirect):
      return try await ending.end(run.step("Complete the sign-in") { try await auth.complete(redirect) }, run)
    case let .magicLink(link):
      if await flow.confirmedLink != link { try await askWhoIsSigningIn(link, run) }
      let result = try await run.step("Confirm the link") { try await confirm(link) }
      return try await ending.end(result, run)
    }
  }

  /// A link signs in to the account that asked for it, which may not be this person's.
  private func askWhoIsSigningIn(_ link: AuthRedirect.MagicLink, _ run: RunContext) async throws {
    let email: String
    if let pending = await flow.pendingLink, pending.link == link {
      email = pending.email
    } else {
      email = try await run.step("Find out whose link it is") { try await auth.email(of: link) }
      await MainActor.run { flow.pendingLink = .init(link: link, email: email) }
    }
    let isMe = try await run.wait("Ask if it's you") {
      try await flow.ask(.init(
        title: "Sign in as \(email)?",
        message: "Go on only if you asked for this link. If this isn't your email, cancel.",
        yes: "Sign in"
      ))
    }
    if !isMe {
      await MainActor.run { flow.pendingLink = nil }
      throw StoppedByUser()
    }
  }

  /// After a refusal the link is of no use. After any other error the same link can be tried again.
  private func confirm(_ link: AuthRedirect.MagicLink) async throws -> AuthResult {
    do {
      let result = try await auth.confirm(link)
      await MainActor.run {
        flow.pendingLink = nil
        flow.confirmedLink = link
      }
      return result
    } catch PortalAuthError.grantRejected {
      await MainActor.run {
        flow.pendingLink = nil
        flow.confirmedLink = nil
      }
      throw PortalAuthError.grantRejected
    }
  }
}

struct NotASignInLink: LocalizedError {
  var errorDescription: String? { "This isn't a sign-in link of this app" }
}

struct SignInNotCompleted: LocalizedError {
  var errorDescription: String? { "The link says that the sign-in wasn't completed" }
}
