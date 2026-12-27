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

  let folder: URL

  private var log: URL { folder.appendingPathComponent("log.jsonl") }
  private var values: URL { folder.appendingPathComponent("log-values.jsonl") }

  func load() -> [LogEntry] {
    let hidden = Dictionary(read(Values.self, from: values).map { ($0.id, $0.values) }) { _, last in last }
    return read(LogEntry.self, from: log).map { entry in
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
    for file in [log, values] where FileManager.default.fileExists(atPath: file.path) {
      try FileManager.default.removeItem(at: file)
    }
  }

  private func append(_ entries: [LogEntry]) throws {
    try write(entries, to: log)
    let hidden = entries.map { Values(id: $0.id, values: $0.message.sensitiveValues) }
    try write(hidden.filter { !$0.values.isEmpty }, to: values)
  }

  // MARK: - One file

  private func read<Line: Decodable>(_: Line.Type, from file: URL) -> [Line] {
    guard let data = try? Data(contentsOf: file) else { return [] }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { try Date.logStyle.parse($0.singleValueContainer().decode(String.self)) }
    // A line that was cut off when the app was closed is skipped.
    return data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(Line.self, from: $0) }
  }

  private func write(_ lines: [some Encodable], to file: URL) throws {
    guard !lines.isEmpty else { return }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .custom { date, encoder in
      var container = encoder.singleValueContainer()
      try container.encode(date.formatted(Date.logStyle))
    }
    let data = try lines.reduce(into: Data()) { $0 += try encoder.encode($1) + [UInt8(ascii: "\n")] }

    if !FileManager.default.fileExists(atPath: file.path) {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try data.write(to: file)
      return
    }
    let handle = try FileHandle(forWritingTo: file)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: data)
  }
}

extension Date {
  /// `2026-12-27T10:41:06.412Z`
  static let logStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}
