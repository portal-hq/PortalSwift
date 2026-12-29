//
//  Answer.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// A value that someone else gives while a use case waits for it, like a tap on "Yes".
@MainActor
final class Answer<Value> {
  private var waiting: CheckedContinuation<Value, Error>?

  var isAwaited: Bool { waiting != nil }

  /// Ends when the value comes, or when the task that waits is cancelled.
  func next() async throws -> Value {
    waiting?.resume(throwing: CancellationError())
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { waiting = $0 }
    } onCancel: {
      Task { @MainActor in
        self.waiting?.resume(throwing: CancellationError())
        self.waiting = nil
      }
    }
  }

  /// The first value counts. Later ones do nothing until someone waits again.
  func give(_ value: Value) {
    waiting?.resume(returning: value)
    waiting = nil
  }
}
