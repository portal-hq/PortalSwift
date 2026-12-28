//
//  UseCaseViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Combine
import Foundation

/// Runs any use case that has no screen of its own. It opens without a result, so an old result
/// can never be read as a new one.
@MainActor
final class UseCaseViewModel: ObservableObject {
  /// Shorter secrets can't be hidden in the logs, so they aren't accepted.
  static let shortestSecret = 6

  let entry: CatalogEntry
  let groupTitle: String
  @Published var inputs: [String: String]
  @Published private(set) var state: AppState
  @Published private(set) var steps: [RunStep] = []
  @Published private(set) var record: RunRecord?
  /// What was written to the log during the run.
  @Published private(set) var log: [LogEntry] = []
  @Published private(set) var startedAt: Date?
  @Published private(set) var isStopping = false
  /// The secret input that has to be filled in before the run can start.
  @Published var missingSecret: CatalogEntry.Input?
  @Published var fileToShare: SharedFile?
  @Published private(set) var problem: String?
  /// The run before this visit to the screen.
  let lastRun: RunRecord?

  private let networks: [Network]
  private let runner: UseCaseRunning
  private let router: AppRouter
  private let appLog: AppLog
  private var progress: RunProgress?

  init(
    entry: CatalogEntry,
    groupTitle: String,
    networks: [Network],
    inputs: [String: String],
    appState: AppStateStore,
    runner: UseCaseRunning,
    router: AppRouter,
    log: AppLog
  ) {
    self.entry = entry
    self.groupTitle = groupTitle
    self.networks = networks
    self.inputs = inputs
    self.runner = runner
    self.router = router
    appLog = log
    lastRun = runner.lastRecord(of: entry.id)
    state = appState.state
    appState.$state.assign(to: &$state)
    if let active = runner.activeRun(of: entry.id) { follow(active) }
  }

  var isRunning: Bool { startedAt != nil && record == nil }
  var canRun: Bool { !isRunning && !state.isLoading }
  var canStop: Bool { isRunning && entry.shape == .flow }
  var needsSignIn: Bool { state.account == .none && entry.requires.contains(.signedIn) }
  var lockReason: String? { entry.lockReason(in: state) }

  var requirements: [(title: String, isMet: Bool)] {
    entry.requires.map { ($0.title, $0.status(in: state) == .met) }
  }

  /// What can be picked for an input. A network input offers the networks of its default's family,
  /// and a use case that moves test money never offers a mainnet.
  func options(for input: CatalogEntry.Input) -> [ChoiceInputRow.Option] {
    guard input.type == .network else { return (input.choices ?? []).map { .init(value: $0, title: $0) } }
    let family = networks.first { $0.id == input.default }?.family
    return networks.filter { $0.family == family && ($0.isTestnet || entry.risk != .testnet) }.map { .init(value: $0.id, title: $0.name) }
  }

  /// The explorer's page of the transaction that the run sent.
  var transactionPage: URL? {
    guard let json = record?.json?.hidden, let value = try? JSONSerialization.jsonObject(with: Data(json.utf8)) else { return nil }
    let result = ResultTree(value)
    guard let hash = result["txHash"]?.leafText, let chainID = result["chainId"]?.leafText else { return nil }
    return networks.first { $0.id == chainID }?.page(ofTransaction: hash)
  }

  /// What an eject returned. The real values are only in memory, so a run from before the app was
  /// closed has none.
  var ejectedKeys: [EjectedKey] {
    struct Result: Decodable { let keys: [EjectedKey] }
    guard entry.risk == .oneWay, record?.outcome == .passed, let json = record?.json?.text(showingSensitive: true) else { return [] }
    return (try? JSONDecoder().decode(Result.self, from: Data(json.utf8)))?.keys ?? []
  }

  /// Starts the run, or asks for the password first. A locked use case ends as "Not run", so it
  /// doesn't ask.
  func run() {
    missingSecret = lockReason == nil ? entry.inputs.first { $0.type == .secret && (inputs[$0.name] ?? "").count < Self.shortestSecret } : nil
    if missingSecret == nil { follow(runner.start(entry, inputs: inputs)) }
  }

  func run(with secret: String, for input: CatalogEntry.Input) {
    inputs[input.name] = secret
    run()
  }

  func stop() {
    isStopping = true
    progress?.stopAfterThisStep()
  }

  func signIn() { router.show(.signIn) }

  func openLastRun() {
    if let lastRun { router.open(.run(lastRun.id)) }
  }

  func share(_ visibility: LogVisibility.Choice) {
    guard let record else { return }
    do {
      fileToShare = try RunExport(title: entry.title, record: record, log: log, visibility: visibility).write()
      problem = nil
    } catch {
      problem = error.displayMessage
    }
  }

  private func follow(_ progress: RunProgress) {
    self.progress = progress
    isStopping = false
    startedAt = progress.startedAt
    log = []
    progress.$steps.assign(to: &$steps)
    progress.$record.assign(to: &$record)
    Task { [weak self, appLog] in
      for await record in progress.$record.values where record != nil {
        let lines = await appLog.entries(ofRun: progress.id)
        if self?.progress === progress { self?.log = lines }
        return
      }
    }
  }
}
