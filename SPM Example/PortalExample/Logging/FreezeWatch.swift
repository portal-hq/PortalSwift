//
//  FreezeWatch.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Measures how long the main thread was blocked. The app can't react to a touch while it is.
///
/// It asks the main thread for an answer, again and again, and times how long that takes.
final class FreezeWatch: @unchecked Sendable {
  private let limit: TimeInterval
  private let onFreeze: @Sendable (TimeInterval) -> Void
  private let queue = DispatchQueue(label: "io.portalhq.example.freeze-watch", qos: .userInteractive)
  // Only used on `queue`.
  private var round = 0

  init(limit: TimeInterval = 0.5, onFreeze: @escaping @Sendable (TimeInterval) -> Void) {
    self.limit = limit
    self.onFreeze = onFreeze
  }

  func start() {
    queue.async { self.round += 1; self.ask(self.round) }
  }

  /// Stop it when the app goes to the background, where iOS pauses the main thread.
  func stop() {
    queue.async { self.round += 1 }
  }

  private func ask(_ current: Int) {
    let asked = DispatchTime.now()
    DispatchQueue.main.async {
      let waited = Double(DispatchTime.now().uptimeNanoseconds - asked.uptimeNanoseconds) / 1_000_000_000
      self.queue.async {
        guard self.round == current else { return }
        if waited > self.limit { self.onFreeze(waited) }
        self.queue.asyncAfter(deadline: .now() + 0.1) {
          if self.round == current { self.ask(current) }
        }
      }
    }
  }
}
