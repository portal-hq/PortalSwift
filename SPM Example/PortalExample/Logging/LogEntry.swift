//
//  LogEntry.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// One line of the log.
struct LogEntry: Codable, Equatable, Identifiable {
  /// Who wrote the line. `system` is the app watching itself, like a blocked main thread.
  enum Source: String, Codable, CaseIterable { case app, useCase, sdk, system }

  let id: Int
  let date: Date
  let level: LogLevel
  let source: Source
  var message: MaskedText
  /// The use case that was running when the line was written, whoever wrote it.
  let run: RunTag?
}

/// Names one run of a use case.
struct RunTag: Codable, Equatable {
  let id: UUID
  let useCaseID: String
}

/// Where every part of the app writes what it does. It can be called from any thread.
protocol AppLog: Sendable {
  func write(_ level: LogLevel, _ source: LogEntry.Source, _ message: String, at date: Date)
  /// Every line from now on belongs to `run`, until this is called again.
  func follow(_ run: RunTag?)
  func entries(ofRun id: UUID) async -> [LogEntry]
}

extension AppLog {
  func write(_ level: LogLevel, _ source: LogEntry.Source, _ message: String) {
    write(level, source, message, at: Date())
  }
}
