//
//  UseCaseRunner.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// What screens need from the runner. Tests replace it with a fake.
@MainActor
protocol UseCaseRunning {
  func start(_ entry: CatalogEntry, inputs: [String: String]) -> RunProgress
  /// The run of this use case that is still going, if there is one.
  func activeRun(of useCaseID: String) -> RunProgress?
  func lastRecord(of useCaseID: String) -> RunRecord?
  func record(_ id: UUID) -> RunRecord?
  /// Every run this device still knows, the newest last.
  var history: [RunRecord] { get }
  var isBusy: Bool { get }
}

/// Runs use cases one at a time, and decides how each one ended. A run belongs to the runner and
/// not to a screen, so leaving the screen doesn't stop it.
@MainActor
final class UseCaseRunner: UseCaseRunning {
  /// Every run since the app was opened, the newest last.
  private var records: [RunRecord] = []
  /// The runs of earlier launches. Saving left their sensitive values out.
  private var earlier: [RunRecord] = []
  private var active: RunProgress?
  /// Work that passed its time limit and hasn't returned yet. The next run waits for it, because
  /// two wallet operations at once would break each other.
  private var overdueWork: Task<Void, Never>?

  private let useCases: [String: UseCase]
  private let journal: RunJournal
  private let masker: Masker
  private let log: AppLog
  private let appState: () -> AppState
  private let config: () -> ConfigSnapshot

  init(
    useCases: [UseCase],
    journal: RunJournal,
    masker: Masker,
    log: AppLog,
    appState: @escaping () -> AppState,
    config: @escaping () -> ConfigSnapshot
  ) {
    self.useCases = Dictionary(uniqueKeysWithValues: useCases.map { ($0.id, $0) })
    self.journal = journal
    self.masker = masker
    self.log = log
    self.appState = appState
    self.config = config
    save {
      let saved = try journal.load()
      earlier = saved.ended
      guard let crashed = saved.crashed else { return }
      records.append(crashed)
      log.follow(RunTag(id: crashed.id, useCaseID: crashed.useCaseID))
      log.write(.error, .useCase, "\(crashed.useCaseID) crashed. The app closed during this run")
      log.follow(nil)
    }
  }

  func activeRun(of useCaseID: String) -> RunProgress? {
    active?.useCaseID == useCaseID ? active : nil
  }

  func lastRecord(of useCaseID: String) -> RunRecord? { records.last { $0.useCaseID == useCaseID } }
  func record(_ id: UUID) -> RunRecord? { history.first { $0.id == id } }
  var history: [RunRecord] { earlier + records }

  var isBusy: Bool { active != nil }

  /// What another use case returned the last time it passed. A value of another user is no use to
  /// this one. Nor is one from before the app was closed: a saved run has its sensitive values and
  /// its user left out.
  func earlierResult(_ source: CatalogEntry.Input.Source) -> String? {
    let user = config().user
    let record = records.last { $0.useCaseID == source.useCase && $0.outcome == .passed && $0.config.user == user }
    return record?.result?[source.path]?.leafText
  }

  func start(_ entry: CatalogEntry, inputs: [String: String]) -> RunProgress {
    let progress = RunProgress(useCaseID: entry.id)
    let reason = active == nil ? entry.lockReason(in: appState()) ?? entry.missingResult(in: inputs) : "Another use case is running"
    guard reason == nil, let useCase = useCases[entry.id] else {
      let ending = Ending(outcome: .notRun, reason: reason ?? "This use case has no code yet")
      // This line doesn't belong to the run that may be going on.
      log.follow(nil)
      report(ending, of: entry, after: 0)
      log.follow(active.map { RunTag(id: $0.id, useCaseID: $0.useCaseID) })
      finish(progress, record(progress, entry, inputs, ending))
      return progress
    }

    active = progress
    save { try journal.begin(record(progress, entry, inputs, Ending(outcome: .crashed, reason: "The app closed during this run"))) }
    Task {
      begin(progress, entry, inputs)
      let ending = await run(useCase, entry, inputs, progress)
      report(ending, of: entry, after: Date().timeIntervalSince(progress.startedAt))
      log.follow(nil)
      let warnings = await log.entries(ofRun: progress.id).filter { $0.source == .system }.map(\.message.hidden)
      active = nil
      finish(progress, record(progress, entry, inputs, ending, warnings: warnings))
    }
    return progress
  }

  private func finish(_ progress: RunProgress, _ record: RunRecord) {
    records.append(record)
    save { try journal.end(record) }
    progress.finish(record)
  }

  private func save(_ work: () throws -> Void) {
    do { try work() } catch { log.write(.error, .app, "Couldn't save the run. \(error.displayMessage)") }
  }

  // MARK: - The run in the log

  private func begin(_ progress: RunProgress, _ entry: CatalogEntry, _ inputs: [String: String]) {
    for input in entry.inputs where isHidden(input) {
      masker.add(secret: inputs[input.name] ?? "")
    }
    log.follow(RunTag(id: progress.id, useCaseID: entry.id))
    log.write(.info, .useCase, "\(entry.id) started")
    for (name, value) in visible(inputs, of: entry).sorted(by: { $0.key < $1.key }) {
      log.write(.debug, .useCase, "Input \(name): \(value)")
    }
  }

  private func report(_ ending: Ending, of entry: CatalogEntry, after duration: TimeInterval) {
    let level: LogLevel
    switch ending.outcome {
    case .passed, .stopped, .notRun: level = .info
    case .blocked, .flaky: level = .warn
    case .failed, .crashed: level = .error
    }
    let reason = [ending.error?.type, ending.reason].compactMap { $0 }.joined(separator: ": ")
    let end = "\(entry.id) \(ending.outcome.title(after: duration).lowercased())"
    log.write(level, .useCase, reason.isEmpty ? end : "\(end). \(reason)")
  }

  /// A password, or a value like an email address.
  private func isHidden(_ input: CatalogEntry.Input) -> Bool { input.type == .secret || masker.isSensitive(field: input.name) }

  /// The inputs that may be shown.
  private func visible(_ inputs: [String: String], of entry: CatalogEntry) -> [String: String] {
    inputs.filter { name, _ in entry.inputs.contains { $0.name == name && !isHidden($0) } }
  }

  // MARK: - One run

  /// How a run ended, before it becomes a record.
  private struct Ending {
    let outcome: RunOutcome
    var reason: String?
    var error: RunError?
    var checks: [CheckResult] = []
    var result: ResultTree?
  }

  private func run(_ useCase: UseCase, _ entry: CatalogEntry, _ inputs: [String: String], _ progress: RunProgress) async -> Ending {
    do {
      if let overdueWork {
        try await TimeLimit.value(of: Task { await overdueWork.value }, within: entry.timeLimit)
      }
      let context = RunContext(inputs: inputs, progress: progress, log: log)
      let work = Task.detached { try await useCase.run(context) }
      let output: UseCaseOutput
      do {
        output = try await TimeLimit.value(of: work, within: entry.timeLimit)
      } catch let error as TimeLimit.Exceeded {
        work.cancel()
        overdueWork = Task { _ = await work.result; overdueWork = nil }
        throw error
      }
      return try judge(output, entry)
    } catch is StoppedByUser {
      return Ending(outcome: .stopped, reason: "You stopped it")
    } catch let empty as NoDataToCheck {
      return Ending(outcome: .notRun, reason: empty.displayMessage)
    } catch {
      let shown = RunError(type: error.displayType, message: masker.mask(error.displayMessage))
      return Ending(outcome: isOutage(error, entry) ? .blocked : .failed, reason: error.displayMessage, error: shown)
    }
  }

  /// A run passes only when the SDK work succeeded and every check holds.
  private func judge(_ output: UseCaseOutput, _ entry: CatalogEntry) throws -> Ending {
    let result = ResultTree(output.value)
    for value in result.texts(inFields: masker.isSensitive) {
      masker.add(secret: value)
    }
    let checks = try entry.checks.map { try $0.evaluate(result) } + output.extraChecks
    let failed = checks.first { !$0.passed }
    return Ending(
      outcome: failed == nil ? .passed : .failed,
      reason: failed.map { "Check failed: \($0.name). \($0.detail)" },
      checks: checks,
      result: result
    )
  }

  /// The network, a rate limit or the partner got in the way, so the run says nothing about the
  /// SDK. A server error of Portal itself is a failure.
  private func isOutage(_ error: Error, _ entry: CatalogEntry) -> Bool {
    if (error as NSError).domain == NSURLErrorDomain { return true }
    switch error as? PortalRequestsError {
    case let .clientError(message, _): return message.hasPrefix("429")
    case .internalServerError: return entry.partner != nil
    default: return false
    }
  }

  private func record(
    _ progress: RunProgress,
    _ entry: CatalogEntry,
    _ inputs: [String: String],
    _ ending: Ending,
    warnings: [String] = []
  ) -> RunRecord {
    RunRecord(
      id: progress.id,
      useCaseID: entry.id,
      startedAt: progress.startedAt,
      duration: Date().timeIntervalSince(progress.startedAt),
      outcome: ending.outcome,
      reason: ending.reason.map(masker.mask),
      steps: progress.steps,
      checks: ending.checks.map { CheckResult(name: $0.name, passed: $0.passed, detail: masker.mask($0.detail).hidden) },
      inputs: visible(inputs, of: entry),
      summary: summary(of: ending.result, entry),
      json: ending.result.map { masker.mask($0.json) },
      error: ending.error,
      warnings: warnings,
      config: config()
    )
  }

  private func summary(of result: ResultTree?, _ entry: CatalogEntry) -> [RunRecord.Row] {
    entry.highlights.compactMap { path in
      guard let value = result?[path] else { return nil }
      return RunRecord.Row(label: path.asLabel, value: masker.mask(value.shortText, in: path.lastField))
    }
  }
}

extension String {
  /// `txHash` of the path `data.txHash`.
  var lastField: String { split(separator: ".").last.map(String.init) ?? self }

  /// The path `data.transactionHash` as "Transaction hash".
  var asLabel: String {
    let words = lastField.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression)
      .split(separator: " ")
      .map { ["Id": "ID", "Ids": "IDs", "Url": "URL"][String($0)] ?? $0.lowercased() }
      .joined(separator: " ")
    return words.prefix(1).uppercased() + words.dropFirst()
  }
}
