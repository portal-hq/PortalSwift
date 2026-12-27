//
//  RunDetailViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// One run that has ended.
@MainActor
final class RunDetailViewModel: ObservableObject {
  let record: RunRecord
  let title: String
  /// What went in, with the names the use-case screen shows.
  let inputs: [(label: String, value: String)]
  @Published private(set) var log: [LogEntry] = []
  @Published var fileToShare: SharedFile?
  @Published private(set) var problem: String?

  private let router: AppRouter
  private let appLog: AppLog

  init(record: RunRecord, entry: CatalogEntry, networks: [Network], router: AppRouter, log: AppLog) {
    self.record = record
    title = entry.title
    inputs = entry.inputs.compactMap { input in
      guard let value = record.inputs[input.name] else { return nil }
      return (input.title, input.type == .network ? networks.first { $0.id == value }?.name ?? value : value)
    }
    self.router = router
    appLog = log
  }

  func load() async { log = await appLog.entries(ofRun: record.id) }

  /// Opens the use case with the inputs of this run.
  func runAgain() { router.open(.rerun(record.id)) }

  func share(_ visibility: LogVisibility.Choice) {
    do {
      fileToShare = try RunExport(title: title, record: record, log: log, visibility: visibility).write()
      problem = nil
    } catch {
      problem = error.displayMessage
    }
  }
}
