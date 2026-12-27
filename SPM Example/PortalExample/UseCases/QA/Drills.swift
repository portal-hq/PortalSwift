//
//  Drills.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// A use case that goes wrong on purpose. The `selftest` suite runs the drills to prove that a
/// report shows each kind of failure. They make no real request.
struct Drill: UseCase {
  let id: String
  private let work: @Sendable () async throws -> UseCaseOutput

  func run(_: RunContext) async throws -> UseCaseOutput { try await work() }

  static let all = [
    Drill(id: "qa.drill.brokenCall") { throw serverError },
    Drill(id: "qa.drill.wrongResult") { UseCaseOutput(["answer": "wrong"]) },
    Drill(id: "qa.drill.hang") {
      try await Task.sleep(nanoseconds: 60_000_000_000)
      return UseCaseOutput([:])
    },
    // The same error as in the first drill. The catalog names a partner for this one.
    Drill(id: "qa.drill.partnerDown") { throw serverError }
  ]

  private static let serverError = PortalRequestsError.internalServerError("503 - Broken on purpose", url: "https://example.com")
}
