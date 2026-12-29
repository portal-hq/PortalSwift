//
//  ClientAuthFlow.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// The sign-in that is going on: the link it waits for, the question it asks, and the code it
/// still needs. All of it is in memory only, because each part can sign someone in.
@MainActor
final class ClientAuthFlow: ObservableObject {
  /// Something only the person can answer.
  struct Question: Equatable {
    let title: String
    let message: String
    let yes: String
  }

  /// A sign-in that ends with a code from an authenticator app.
  struct CodeStep: Equatable {
    let userJwt: String
    /// What an authenticator app needs to make codes. Portal sends it only the first time.
    let setupLink: String?
  }

  /// A magic link whose owner is known, but that isn't confirmed yet.
  struct PendingLink: Equatable {
    let link: AuthRedirect.MagicLink
    let email: String
  }

  @Published private(set) var question: Question?
  @Published private(set) var codeStep: CodeStep?

  /// Portal answers only a few questions about each link, so the answer is kept.
  var pendingLink: PendingLink?
  /// Opening a link again after it was confirmed is safe: the SDK gives the same answer again.
  var confirmedLink: AuthRedirect.MagicLink?

  private let links = Answer<String>()
  private let answers = Answer<Bool>()

  /// Returns false when nothing waits for the link.
  func receive(_ link: String) -> Bool {
    guard links.isAwaited else { return false }
    links.give(link)
    return true
  }

  func nextLink() async throws -> String { try await links.next() }

  func ask(_ question: Question) async throws -> Bool {
    self.question = question
    defer { self.question = nil }
    return try await answers.next()
  }

  func answer(_ isYes: Bool) { answers.give(isYes) }

  func needCode(_ step: CodeStep) { codeStep = step }

  /// Forgets the sign-in, because it ended.
  func end() {
    codeStep = nil
    pendingLink = nil
  }
}
