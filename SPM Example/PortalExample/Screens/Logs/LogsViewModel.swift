//
//  LogsViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Combine
import Foundation

/// Serves the list of lines and the detail of one line.
@MainActor
final class LogsViewModel: ObservableObject {
  @Published var search = ""
  /// `nil` shows every level.
  @Published var level: LogLevel?
  /// `nil` shows every source.
  @Published var source: LogEntry.Source?
  /// The newest line first.
  @Published private(set) var rows: [LogEntry] = []
  @Published var fileToShare: SharedFile?
  @Published private(set) var problem: String?

  let visibility: LogVisibility
  private let store: LogStore
  private let config: () -> ConfigSnapshot
  private let runner: UseCaseRunning
  private let title: (RunRecord) -> String
  private let router: AppRouter
  @Published private var entries: [LogEntry] = []
  private var updates: Task<Void, Never>?

  init(
    store: LogStore, visibility: LogVisibility, config: @escaping () -> ConfigSnapshot, runner: UseCaseRunning,
    title: @escaping (RunRecord) -> String, router: AppRouter
  ) {
    self.store = store
    self.visibility = visibility
    self.config = config
    self.runner = runner
    self.title = title
    self.router = router

    $entries
      .combineLatest(visibility.$choice, $search)
      .combineLatest($level, $source)
      .map { ($0.0, $0.1, $0.2, $1, $2) }
      .map(Self.filter)
      .assign(to: &$rows)

    // A busy SDK writes many lines a second. The list doesn't need to redraw for each one.
    let changes = store.changes.throttle(for: 0.3, scheduler: DispatchQueue.main, latest: true).values
    updates = Task { [weak self, store] in
      self?.entries = await store.entries()
      for await _ in changes {
        self?.entries = await store.entries()
      }
    }
  }

  deinit { updates?.cancel() }

  func entry(_ id: Int) -> LogEntry? { entries.first { $0.id == id } }

  func clear() { store.clear() }
  func done() { router.isShowingLogs = false }

  /// Old runs are gone, while their lines can still be in the log.
  func canOpen(_ run: RunTag) -> Bool { runner.record(run.id) != nil }

  func open(_ run: RunTag) {
    done()
    router.open(.run(run.id))
  }

  /// Shares the whole log. The search and the filters only change what the screen shows.
  func share() { share(entries) }

  func share(_ entries: [LogEntry]) { share(export(entries)) }

  /// The log and every run in one file.
  func saveAll() { share(HistoryExport(runs: runner.history, log: export(entries), title: title)) }

  private func export(_ entries: [LogEntry]) -> LogExport {
    LogExport(entries: entries, visibility: visibility.choice, config: config())
  }

  private func share(_ export: TextExport) {
    do {
      fileToShare = try export.write()
      problem = nil
    } catch {
      problem = error.displayMessage
    }
  }

  private static func filter(
    _ entries: [LogEntry], _ choice: LogVisibility.Choice, _ search: String, _ level: LogLevel?, _ source: LogEntry.Source?
  ) -> [LogEntry] {
    let text = search.trimmingCharacters(in: .whitespaces)
    return entries.reversed().filter { entry in
      choice.includes(entry)
        && (level == nil || entry.level == level)
        && (source == nil || entry.source == source)
        && (text.isEmpty || entry.searchText(choice).localizedCaseInsensitiveContains(text))
    }
  }
}

private extension LogEntry {
  /// Searching must not find a value that is hidden.
  func searchText(_ choice: LogVisibility.Choice) -> String {
    (run?.useCaseID ?? "") + " " + message.text(showingSensitive: choice.showsSensitive)
  }
}
