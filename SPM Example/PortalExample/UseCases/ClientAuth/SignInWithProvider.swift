//
//  SignInWithProvider.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Signs in with Google or Apple, over the app or in the browser.
struct SignInWithProvider: UseCase {
  let id: String
  let provider: SignInProvider
  let auth: ClientAuthCalls
  let redirect: CompleteRedirect
  /// Opens a page in the browser, and says if there was one.
  let openBrowser: @MainActor (URL) async -> Bool

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    guard run.inputs["browser"] == "External browser" else {
      return try await redirect.ending.end(run.wait("Sign in with \(provider.rawValue)") { try await signIn() }, run)
    }
    let page = try await run.step("Get the sign-in page") { try await auth.page(of: provider) }
    try await run.step("Open the browser") {
      guard await openBrowser(page) else { throw NoBrowser() }
    }
    let link = try await run.wait("Wait for the browser") { try await redirect.flow.nextLink() }
    return try await redirect.complete(link, run)
  }

  private func signIn() async throws -> AuthResult {
    do {
      return try await auth.signIn(with: provider)
    } catch PortalAuthSignInError.closed {
      throw StoppedByUser()
    }
  }
}

struct NoBrowser: LocalizedError {
  var errorDescription: String? { "No browser opened the sign-in page" }
}
