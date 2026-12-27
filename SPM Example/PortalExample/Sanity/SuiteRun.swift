//
//  SuiteRun.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// One use case of a suite, and how it went.
struct SuiteCase: Identifiable {
  enum State {
    case waiting, running
    case ended(RunRecord)
    /// It couldn't start, for this reason.
    case skipped(String)
  }

  /// Its place in the suite. A use case can come twice.
  let id: Int
  let entry: CatalogEntry
  let part: String
  var state = State.waiting

  var record: RunRecord? {
    if case let .ended(record) = state { return record }
    return nil
  }

  /// `nil` until it has ended.
  var outcome: RunOutcome? {
    if case .skipped = state { return .notRun }
    return record?.outcome
  }

  /// Why it didn't pass.
  var reason: MaskedText? {
    if case let .skipped(reason) = state { return MaskedText(parts: [.init(text: reason, isSensitive: false)]) }
    return record?.reason
  }
}

/// One run of a suite. It is the live progress first, and the report once it has ended.
@MainActor
final class SuiteRun: ObservableObject, Identifiable {
  let id = UUID()
  let suite: Suite
  let config: ConfigSnapshot
  let startedAt = Date()
  @Published var cases: [SuiteCase]
  @Published var endedAt: Date?
  @Published private(set) var isStopping = false

  init(suite: Suite, parts: [SuitePart], config: ConfigSnapshot) {
    self.suite = suite
    self.config = config
    let all = parts.flatMap { part in part.entries.map { ($0, part.title) } }
    cases = all.enumerated().map { SuiteCase(id: $0.offset, entry: $0.element.0, part: $0.element.1) }
  }

  /// The use case that is running ends normally, and the others don't start.
  func stop() { isStopping = true }

  var finished: Int { cases.filter { $0.outcome != nil }.count }
  var duration: TimeInterval { (endedAt ?? Date()).timeIntervalSince(startedAt) }

  /// The cases by how they ended, with what needs attention first.
  var results: [(outcome: RunOutcome, cases: [SuiteCase])] {
    [RunOutcome.crashed, .failed, .blocked, .stopped, .notRun, .passed]
      .map { outcome in (outcome, cases.filter { $0.outcome == outcome }) }
      .filter { !$0.cases.isEmpty }
  }

  /// `6 passed, 1 failed`
  var summary: String {
    results.reversed().map { "\($0.cases.count) \($0.outcome.title.lowercased())" }.joined(separator: ", ")
  }

  /// Only a suite where every case passed counts as passed.
  var tone: Tone { results.first?.outcome.tone ?? .neutral }
}
