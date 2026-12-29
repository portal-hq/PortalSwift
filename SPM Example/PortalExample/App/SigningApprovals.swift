//
//  SigningApprovals.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Answers the SDK when it asks before a signature. It says yes by itself, unless the user wants to
/// be asked. Then each request waits on screen for its answer, one after the other.
@MainActor
final class SigningApprovals: ObservableObject {
  private struct Waiting {
    let request: SigningRequest
    let answer: CheckedContinuation<Bool, Never>
  }

  @Published private var waiting: [Waiting] = []
  private let isAsked: () -> Bool
  /// True while a use case runs that is about the question itself.
  private var asksAnyway = false

  init(isAsked: @escaping () -> Bool) {
    self.isAsked = isAsked
  }

  /// The request on screen.
  var pending: SigningRequest? { waiting.first?.request }

  func isApproved(_ request: SigningRequest) async -> Bool {
    guard asksAnyway || isAsked() else { return true }
    return await withCheckedContinuation { waiting.append(Waiting(request: request, answer: $0)) }
  }

  func approve() { answer(true) }
  func reject() { answer(false) }

  /// Nobody is there to answer any more.
  func rejectAll() {
    while pending != nil {
      reject()
    }
  }

  /// Asks for every signature in `work`, whatever the setting is.
  func ask<Value: Sendable>(during work: @Sendable () async throws -> Value) async throws -> Value {
    asksAnyway = true
    defer { asksAnyway = false }
    return try await withTaskCancellationHandler(operation: work) { Task { @MainActor in self.rejectAll() } }
  }

  private func answer(_ isApproved: Bool) {
    guard !waiting.isEmpty else { return }
    waiting.removeFirst().answer.resume(returning: isApproved)
  }
}
