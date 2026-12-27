//
//  UseCase.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// One SDK action the app can run. The catalog describes it, this does it.
protocol UseCase {
  /// Matches an entry in `catalog.json`.
  var id: String { get }

  func run(_ run: RunContext) async throws -> UseCaseOutput
}

struct UseCaseOutput {
  /// Any SDK type. The app reads its fields to show and check them.
  let value: Any
  /// Checks the catalog can't describe.
  var extraChecks: [CheckResult] = []

  init(_ value: Any, extraChecks: [CheckResult] = []) {
    self.value = value
    self.extraChecks = extraChecks
  }
}

/// What a use case gets to work with: its inputs, and a way to report its steps.
@MainActor
final class RunContext {
  nonisolated let inputs: [String: String]
  private let progress: RunProgress
  private let log: AppLog

  init(inputs: [String: String], progress: RunProgress, log: AppLog) {
    self.inputs = inputs
    self.progress = progress
    self.log = log
  }

  nonisolated func input(_ name: String) throws -> String {
    guard let value = inputs[name]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
      throw MissingInput(name: name)
    }
    return value
  }

  /// Runs one step of a flow and reports how it went. If the user asked to stop, the next step
  /// doesn't start.
  func step<Value>(_ name: String, _ work: () async throws -> Value) async throws -> Value {
    if progress.isStopRequested { throw StoppedByUser() }
    let started = Date()
    progress.begin(step: name)
    log.write(.info, .useCase, "Step started: \(name)")
    do {
      let value = try await work()
      end(step: name, .passed, startedAt: started)
      return value
    } catch {
      end(step: name, .failed, startedAt: started)
      throw error
    }
  }

  private func end(step name: String, _ outcome: RunOutcome, startedAt: Date) {
    let duration = Date().timeIntervalSince(startedAt)
    progress.endStep(outcome, after: duration)
    log.write(.info, .useCase, "Step \(outcome.title.lowercased()): \(name), after \(duration.asSeconds)")
  }
}

struct MissingInput: LocalizedError {
  let name: String
  var errorDescription: String? { "Enter a value for \(name)" }
}

struct StoppedByUser: Error {}

/// A run while it happens. The screen watches it; the runner and the use case write to it.
@MainActor
final class RunProgress: ObservableObject {
  let id = UUID()
  let useCaseID: String
  let startedAt = Date()
  @Published private(set) var steps: [RunStep] = []
  @Published private(set) var isStopRequested = false
  /// Set once, when the run ends.
  @Published private(set) var record: RunRecord?

  init(useCaseID: String) {
    self.useCaseID = useCaseID
  }

  func stopAfterThisStep() { isStopRequested = true }

  func finish(_ record: RunRecord) { self.record = record }

  /// Waits for the run to end.
  func end() async throws -> RunRecord {
    for await record in $record.values {
      if let record { return record }
    }
    throw CancellationError()
  }

  fileprivate func begin(step name: String) { steps.append(RunStep(name: name)) }

  fileprivate func endStep(_ outcome: RunOutcome, after duration: TimeInterval) {
    guard let last = steps.indices.last else { return }
    steps[last].outcome = outcome
    steps[last].duration = duration
  }
}
