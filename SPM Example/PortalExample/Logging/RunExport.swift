//
//  RunExport.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// One run written out as text: what went in, what came back, and what was logged meanwhile.
struct RunExport: TextExport {
  let title: String
  let record: RunRecord
  let log: [LogEntry]
  let visibility: LogVisibility.Choice

  var name: String { "portal-example-\(record.useCaseID)" }

  var contents: [(label: String, value: String)] {
    [("Run", title), ("Log lines", "\(log.filter(visibility.includes).count)")] + visibility.rows
  }

  var text: String {
    sections.filter { !$0.lines.isEmpty }.map { ([$0.title] + $0.lines).joined(separator: "\n") }.joined(separator: "\n\n") + "\n"
  }

  private var sections: [(title: String, lines: [String])] {
    let outcome = "\(record.outcome.title) after \(record.duration.asSeconds), started \(record.startedAt.formatted(Date.logStyle))"
    return [
      ("\(title) (\(record.useCaseID))", [outcome] + [record.reason.map(shown)].compactMap { $0 } + visibility.rows.map { "\($0.label): \($0.value)" }),
      ("Config", record.config.rows(showingSensitive: visibility.showsSensitive).map { "\($0.label): \($0.value)" }),
      ("Inputs", record.inputs.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }),
      ("Steps", record.steps.map { "\($0.outcome?.title ?? "Running"): \($0.name), \($0.duration.asSeconds)" }),
      ("Checks", record.checks.map { "\($0.passed ? "Passed" : "Failed"): \($0.name). \($0.passed ? "" : $0.detail)" }),
      ("Error", record.error.map { ["\($0.type): \(shown($0.message))"] } ?? []),
      ("Warnings", record.warnings),
      ("Result", record.json.map { [shown($0)] } ?? []),
      ("Log", log.filter(visibility.includes).map { $0.line(showingSensitive: visibility.showsSensitive) })
    ]
  }

  private func shown(_ text: MaskedText) -> String { text.text(showingSensitive: visibility.showsSensitive) }
}
