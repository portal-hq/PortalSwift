//
//  JSONLines.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// A file with one JSON value on each line. Adding a line never rewrites the ones before it, and a
/// line that was cut off when the app was closed is skipped.
struct JSONLines<Line: Codable> {
  let file: URL

  func read() -> [Line] {
    guard let data = try? Data(contentsOf: file) else { return [] }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { try Date.logStyle.parse($0.singleValueContainer().decode(String.self)) }
    return data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(Line.self, from: $0) }
  }

  func append(_ lines: [Line]) throws {
    guard !lines.isEmpty else { return }
    let data = try text(of: lines)
    if !FileManager.default.fileExists(atPath: file.path) {
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: file)
      return
    }
    let handle = try FileHandle(forWritingTo: file)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: data)
  }

  /// The old lines stay until the new ones are on the disk, so closing the app in the middle loses nothing.
  func replaceAll(with lines: [Line]) throws {
    try text(of: lines).write(to: file, options: .atomic)
  }

  private func text(of lines: [Line]) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .custom { date, encoder in
      var container = encoder.singleValueContainer()
      try container.encode(date.formatted(Date.logStyle))
    }
    return try lines.reduce(into: Data()) { $0 += try encoder.encode($1) + [UInt8(ascii: "\n")] }
  }

  func remove() throws {
    if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
  }
}

extension Date {
  /// `2026-12-27T10:41:06.412Z`
  static let logStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}
