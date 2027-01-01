//
//  LogStore.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Combine
import Foundation

/// The one log of the app. The app, every run and the SDK write to it, and it survives a restart.
///
/// Lines are masked and saved on a queue of its own, so writing one never makes the caller wait.
final class LogStore: AppLog, @unchecked Sendable {
  /// Fires after the log changed, from any thread.
  let changes = PassthroughSubject<Void, Never>()

  private let masker: Masker
  private let files: LogFiles
  private let limit: Int
  private let longestMessage = 20000
  private let queue = DispatchQueue(label: "io.portalhq.example.log")
  // Only used on `queue`.
  private var all: [LogEntry] = []
  private var run: RunTag?

  init(folder: URL, masker: Masker, limit: Int = 5000) {
    self.masker = masker
    self.limit = limit
    files = LogFiles(folder: folder)
    queue.async { self.all = self.files.load() }
    masker.onNewSecret = { [weak self] in self?.hide($0) }
  }

  func write(_ level: LogLevel, _ source: LogEntry.Source, _ message: String, at date: Date) {
    queue.async { [self] in
      let text = masker.mask(message).shortened(to: longestMessage)
      let entry = LogEntry(id: (all.last?.id ?? 0) + 1, date: date, level: level, source: source, message: text, run: run)
      all.append(entry)
      if all.count > limit + limit / 10 {
        all = all.suffix(limit)
        save { try files.replace(with: all) }
      } else {
        save { try files.append(entry) }
      }
    }
  }

  func follow(_ run: RunTag?) {
    queue.async { self.run = run }
  }

  func entries() async -> [LogEntry] {
    await withCheckedContinuation { done in
      queue.async { done.resume(returning: self.all) }
    }
  }

  func entries(ofRun id: UUID) async -> [LogEntry] {
    await entries().filter { $0.run?.id == id }
  }

  func clear() {
    queue.async { [self] in
      all = []
      save { try files.clear() }
    }
  }

  /// A value can turn out to be secret after a line with it was written, like a private key the
  /// SDK has just returned.
  private func hide(_ secret: String) {
    queue.async { [self] in
      let updated = all.map { entry in
        var entry = entry
        entry.message = entry.message.hiding(secret)
        return entry
      }
      guard updated != all else { return }
      all = updated
      save { try files.replace(with: all) }
    }
  }

  /// The log can't report its own failure, so a file that can't be written stops a debug build.
  private func save(_ work: () throws -> Void) {
    do { try work() } catch { assertionFailure("Couldn't save the log: \(error)") }
    changes.send()
  }
}
