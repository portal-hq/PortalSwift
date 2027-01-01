//
//  ActionReviews.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// What a Perps or Borrow action is going to do.
struct ActionReview {
  let title: String
  let details: [(label: String, value: String)]
}

/// Lets a run wait until the user has seen what an action does. When the confirmation is turned off in
/// Settings, nothing waits.
@MainActor
final class ActionReviews: ObservableObject {
  @Published private(set) var pending: ActionReview?
  private let isAsked: () -> Bool
  private let answer = Answer<Bool>()

  init(isAsked: @escaping () -> Bool) {
    self.isAsked = isAsked
  }

  func approve(_ review: ActionReview) async throws {
    guard isAsked() else { return }
    pending = review
    defer { pending = nil }
    guard try await answer.next() else { throw StoppedByUser() }
  }

  func sign() { answer.give(true) }
  func cancel() { answer.give(false) }
}

extension ResultTree {
  /// The fields that have a value, ready to show.
  var details: [(label: String, value: String)] {
    guard case let .object(fields) = self else { return [] }
    return fields.filter { !$0.value.isEmpty }.map { ($0.name.asLabel, $0.value.shortText) }
  }
}
