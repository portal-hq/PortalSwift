//
//  RunRecord.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

enum RunOutcome: String, Codable {
  case passed, failed, crashed, blocked, stopped, notRun
  /// Failed first and passed on the second try. Only a suite tries again.
  case flaky

  var title: String {
    switch self {
    case .passed: return "Passed"
    case .failed: return "Failed"
    case .crashed: return "Crashed"
    case .blocked: return "Blocked"
    case .stopped: return "Stopped"
    case .notRun: return "Not run"
    case .flaky: return "Flaky"
    }
  }

  /// `Passed after 4.2 s`. The other two never got to an end, so they have no duration.
  func title(after duration: TimeInterval) -> String {
    self == .notRun || self == .crashed ? title : "\(title) after \(duration.asSeconds)"
  }
}

extension TimeInterval {
  /// `4.2 s`
  var asSeconds: String { String(format: "%.1f s", self) }
}

struct RunStep: Codable, Equatable, Identifiable {
  let name: String
  /// `nil` while the step runs.
  var outcome: RunOutcome?
  var duration: TimeInterval = 0
  var id: String { name }
}

/// An error, as the SDK gave it.
struct RunError: Codable, Equatable {
  let type: String
  let message: MaskedText
}

extension Error {
  /// What to show for this error.
  var displayMessage: String {
    if isSystemError { return localizedDescription }
    return (self as? LocalizedError)?.errorDescription ?? "\(self as Any)"
  }

  /// What kind of error it is. An enum's case says more than its type, like
  /// `PortalRequestsError.unauthorized`.
  var displayType: String {
    let nsError = self as NSError
    if isSystemError { return "\(nsError.domain) \(nsError.code)" }
    let mirror = Mirror(reflecting: self)
    let caseName = mirror.displayStyle == .enum ? ".\(mirror.children.first?.label ?? "\(self as Any)")" : ""
    return "\(concreteType)\(caseName)"
  }

  private var isSystemError: Bool { concreteType is NSError.Type || self is URLError }

  /// Without the cast, Swift answers `Error` for every error.
  private var concreteType: Any.Type { type(of: self as Any) }
}

/// Everything about one run. It is what the result screen shows and what a report is made of.
struct RunRecord: Codable, Identifiable {
  struct Row: Codable, Equatable {
    let label: String
    let value: MaskedText
  }

  let id: UUID
  let useCaseID: String
  let startedAt: Date
  let duration: TimeInterval
  let outcome: RunOutcome
  /// Why it didn't pass.
  let reason: MaskedText?
  let steps: [RunStep]
  let checks: [CheckResult]
  let inputs: [String: String]
  let summary: [Row]
  let json: MaskedText?
  let error: RunError?
  /// What went wrong around the run without changing its outcome, like a blocked main thread.
  let warnings: [String]
  let config: ConfigSnapshot

  /// The fields of the result again. A sensitive one has dots for its value.
  var result: ResultTree? {
    json.flatMap { try? JSONSerialization.jsonObject(with: Data($0.hidden.utf8)) }.map { ResultTree($0) }
  }
}
