//
//  SanityReport.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// A suite that has ended, written out as text.
struct SanityReport: TextExport {
  let suite: Suite
  let summary: String
  let startedAt: Date
  let duration: TimeInterval
  let config: ConfigSnapshot
  let results: [(outcome: RunOutcome, cases: [SuiteCase])]
  let visibility: LogVisibility.Choice

  @MainActor
  init(run: SuiteRun, visibility: LogVisibility.Choice) {
    suite = run.suite
    summary = run.summary
    startedAt = run.startedAt
    duration = run.duration
    config = run.config
    results = run.results
    self.visibility = visibility
  }

  var name: String { "portal-example-sanity-\(suite.rawValue)" }

  var contents: [(label: String, value: String)] {
    [("Suite", suite.title), ("Result", summary)] + visibility.rows
  }

  var text: String {
    let header = [
      "Sanity: \(suite.title)",
      "\(summary), in \(duration.asSeconds), started \(startedAt.formatted(Date.logStyle))"
    ]
    let settings = config.rows(showingSensitive: visibility.showsSensitive).filter { $0.label != "User" && $0.label != "Account" }
    let sections = [header, settings.map { "\($0.label): \($0.value)" }] + results.map { [$0.outcome.title] + $0.cases.map(line) }
    return sections.map { $0.joined(separator: "\n") }.joined(separator: "\n\n") + "\n"
  }

  private func line(_ test: SuiteCase) -> String {
    let user = test.record?.config.user.map { "user \(shown($0))" }
    let details = [test.part, test.record?.duration.asSeconds, user, test.reason.map(shown)]
    return "- \(test.entry.id): \(details.compactMap { $0 }.joined(separator: " · "))"
  }

  private func shown(_ text: MaskedText) -> String { text.text(showingSensitive: visibility.showsSensitive) }
}
