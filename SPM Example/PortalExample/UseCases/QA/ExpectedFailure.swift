//
//  ExpectedFailure.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// The error a step had to end with.
struct ExpectedFailure {
  let error: String
  let message: String

  init(_ error: Error) {
    self.error = error.displayType
    message = error.displayMessage
  }
}

struct DidNotFail: LocalizedError {
  var errorDescription: String? { "It worked, but it had to fail" }
}

extension RunContext {
  /// Runs a step that has to fail. Any error but the right one is a failure like in every other step.
  func mustFail(
    _ step: String, with isRight: (Error) -> Bool, _ work: () async throws -> Void
  ) async throws -> ExpectedFailure {
    try await self.step(step) {
      do {
        try await work()
      } catch where isRight(error) {
        return ExpectedFailure(error)
      }
      throw DidNotFail()
    }
  }
}
