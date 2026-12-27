//
//  LogFiles.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Keeps the log on the device, one line of JSON for each entry, in two files:
///
/// - `log.jsonl` has every line with its sensitive values left out, so it can be copied anywhere.
/// - `log-values.jsonl` has only those values.
struct LogFiles {
  private struct Values: Codable {
    let id: Int
    let values: [String]
  }

  private let log: JSONLines<LogEntry>
  private let values: JSONLines<Values>

  init(folder: URL) {
    log = JSONLines(file: folder.appendingPathComponent("log.jsonl"))
    values = JSONLines(file: folder.appendingPathComponent("log-values.jsonl"))
  }

  func load() -> [LogEntry] {
    let hidden = Dictionary(values.read().map { ($0.id, $0.values) }) { _, last in last }
    return log.read().map { entry in
      var entry = entry
      entry.message = entry.message.restoring(hidden[entry.id] ?? [])
      return entry
    }
  }

  func append(_ entry: LogEntry) throws {
    try append([entry])
  }

  func replace(with entries: [LogEntry]) throws {
    try clear()
    try append(entries)
  }

  func clear() throws {
    try log.remove()
    try values.remove()
  }

  private func append(_ entries: [LogEntry]) throws {
    try log.append(entries)
    let hidden = entries.map { Values(id: $0.id, values: $0.message.sensitiveValues) }
    try values.append(hidden.filter { !$0.values.isEmpty })
  }
}
