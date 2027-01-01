//
//  SuiteRun.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// One use case of a suite, and how it ended.
struct SuiteCase: Identifiable {
  struct Ending: Codable, Equatable {
    var outcome: RunOutcome
    /// Why it didn't pass.
    var reason: MaskedText?
    /// The run that has the details. `nil` if it never started.
    var runID: UUID?
    var duration: TimeInterval?
    var user: MaskedText?

    init(_ record: RunRecord) {
      outcome = record.outcome
      reason = record.reason
      runID = record.id
      duration = record.duration
      user = record.config.user
    }

    /// It couldn't start.
    init(skipped reason: String) {
      outcome = .notRun
      self.reason = MaskedText(parts: [.init(text: reason, isSensitive: false)])
    }
  }

  /// Its place in the suite. A use case can come twice.
  let id: Int
  let entry: CatalogEntry
  let part: String
  var isRunning = false
  /// `nil` until it has ended.
  var ending: Ending?

  var outcome: RunOutcome? { ending?.outcome }

  /// Tells the same use case in two journeys apart, and stays the same in the next run.
  var key: String { "\(part) \(entry.id)" }
}

/// One run of a suite on this device.
@MainActor
final class SuiteRun: ObservableObject, Identifiable {
  /// The suite stopped in front of a use case that only a person can finish.
  struct Pause {
    let entry: CatalogEntry
    let person: CatalogEntry.Person
    let answer: (Answer) -> Void
  }

  enum Answer {
    /// `typed` is what only the person knew, like an email address.
    case goOn(typed: String)
    case skip
  }

  let id: UUID
  let suite: Suite
  let config: ConfigSnapshot
  let startedAt: Date
  /// What didn't pass the last time this suite ran here. `nil` when it is the first time.
  let failedBefore: Set<String>?
  @Published var cases: [SuiteCase]
  @Published private(set) var pause: Pause?
  @Published private(set) var isStopping = false
  @Published private(set) var hasEnded: Bool
  /// `nil` while it doesn't run.
  @Published private var runningSince: Date?
  /// How long it ran before the app was closed.
  private var timeBefore: TimeInterval

  init(
    id: UUID = UUID(), suite: Suite, config: ConfigSnapshot, startedAt: Date = Date(), duration: TimeInterval = 0, hasEnded: Bool = false,
    failedBefore: Set<String>? = nil, cases: [SuiteCase]
  ) {
    self.id = id
    self.suite = suite
    self.config = config
    self.startedAt = startedAt
    self.hasEnded = hasEnded
    self.failedBefore = failedBefore
    self.cases = cases
    timeBefore = duration
  }

  convenience init(suite: Suite, parts: [SuitePart], config: ConfigSnapshot, failedBefore: Set<String>? = nil) {
    let all = parts.flatMap { part in part.entries.map { ($0, part.title) } }
    self.init(
      suite: suite, config: config, failedBefore: failedBefore,
      cases: all.enumerated().map { SuiteCase(id: $0.offset, entry: $0.element.0, part: $0.element.1) }
    )
  }

  /// The use case that is running ends normally, and the others don't start.
  func stop() {
    isStopping = true
    pause?.answer(.skip)
  }

  /// Waits until the person is ready for a use case.
  func ask(_ person: CatalogEntry.Person, about entry: CatalogEntry) async -> Answer {
    await withCheckedContinuation { continuation in
      pause = Pause(entry: entry, person: person) { [weak self] answer in
        // A second tap comes too late.
        guard self?.pause != nil else { return }
        self?.pause = nil
        continuation.resume(returning: answer)
      }
    }
  }

  func begin() { runningSince = Date() }

  func end() {
    timeBefore = duration
    runningSince = nil
    hasEnded = true
  }

  var isRunning: Bool { runningSince != nil }
  /// The app closed before the suite was done, and it can go on from there.
  var isInterrupted: Bool { !hasEnded && !isRunning }
  var duration: TimeInterval { timeBefore + (runningSince.map { Date().timeIntervalSince($0) } ?? 0) }

  var finished: Int { cases.filter { $0.ending != nil }.count }

  /// The cases that another run could change.
  var failures: [SuiteCase] {
    cases.filter { [.crashed, .failed, .blocked, .stopped].contains($0.outcome) }
  }

  /// The cases by how they ended, with what needs attention first.
  var results: [Result] {
    RunOutcome.byAttention.flatMap { outcome -> [Result] in
      let group = cases.filter { $0.outcome == outcome }
      guard outcome == .failed, let failedBefore else { return [Result(title: outcome.title, outcome: outcome, cases: group)] }
      return [
        Result(title: "Failed, new since the last run", outcome: outcome, cases: group.filter { !failedBefore.contains($0.key) }),
        Result(title: "Failed last time too", outcome: outcome, cases: group.filter { failedBefore.contains($0.key) })
      ]
    }
    .filter { !$0.cases.isEmpty }
  }

  struct Result: Identifiable {
    let title: String
    let outcome: RunOutcome
    let cases: [SuiteCase]
    var id: String { title }
  }

  /// `6 passed, 1 failed`
  var summary: String {
    RunOutcome.byAttention.reversed().compactMap { outcome in
      let count = cases.filter { $0.outcome == outcome }.count
      return count == 0 ? nil : "\(count) \(outcome.title.lowercased())"
    }.joined(separator: ", ")
  }

  /// Only a suite where every case passed counts as passed.
  var tone: Tone { results.first?.outcome.tone ?? .neutral }
}

private extension RunOutcome {
  /// What needs attention comes first.
  static let byAttention: [RunOutcome] = [.crashed, .failed, .blocked, .flaky, .stopped, .notRun, .passed]
}
