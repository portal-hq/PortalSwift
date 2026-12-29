//
//  SuiteHistory.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Keeps the newest suites on the device, each in a file of its own. So a report outlives the app, and
/// a suite that was interrupted can go on. Sensitive values are left out, as in every saved run.
struct SuiteHistory {
  /// A suite with the IDs of its use cases. The catalog has the rest.
  struct Saved: Codable {
    struct Case: Codable {
      let useCaseID: String
      let part: String
      let isRunning: Bool
      let ending: SuiteCase.Ending?
    }

    let id: UUID
    let suite: Suite
    let config: ConfigSnapshot
    let startedAt: Date
    let duration: TimeInterval
    let hasEnded: Bool
    let failedBefore: Set<String>?
    let cases: [Case]
  }

  private let most = 20
  private let folder: URL

  init(folder: URL) { self.folder = folder }

  @MainActor
  func save(_ run: SuiteRun) throws {
    let cases = run.cases.map { Saved.Case(useCaseID: $0.entry.id, part: $0.part, isRunning: $0.isRunning, ending: $0.ending) }
    let saved = Saved(
      id: run.id, suite: run.suite, config: run.config, startedAt: run.startedAt, duration: run.duration, hasEnded: run.hasEnded, failedBefore: run.failedBefore,
      cases: cases
    )
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try JSONEncoder().encode(saved).write(to: folder.appendingPathComponent("\(run.id).json"), options: .atomic)
  }

  /// The newest first. A suite from an older catalog can name a use case that is gone, and then the
  /// whole suite is left out. Call it once, at launch: it removes what is too old.
  func load() -> [Saved] {
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    let all = files.compactMap { file in
      (try? JSONDecoder().decode(Saved.self, from: Data(contentsOf: file))).map { (file, $0) }
    }.sorted { $0.1.startedAt > $1.1.startedAt }
    all.dropFirst(most).forEach { try? FileManager.default.removeItem(at: $0.0) }
    return all.prefix(most).map(\.1)
  }
}

extension SuiteRun {
  /// A suite of an earlier launch. The run that the app didn't survive is the last one of its use case.
  convenience init?(_ saved: SuiteHistory.Saved, catalog: Catalog, lastRecord: (String) -> RunRecord?) {
    var cases: [SuiteCase] = []
    for (index, test) in saved.cases.enumerated() {
      guard let entry = catalog.entry(test.useCaseID) else { return nil }
      var ending = test.ending
      if test.isRunning, let crashed = lastRecord(entry.id), crashed.outcome == .crashed, crashed.startedAt >= saved.startedAt {
        ending = .init(crashed)
      }
      cases.append(SuiteCase(id: index, entry: entry, part: test.part, ending: ending))
    }
    self.init(
      id: saved.id, suite: saved.suite, config: saved.config, startedAt: saved.startedAt, duration: saved.duration, hasEnded: saved.hasEnded,
      failedBefore: saved.failedBefore, cases: cases
    )
  }
}
