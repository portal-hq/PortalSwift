//
//  RunStatusStrip.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// Says how a run goes, in the strip under the header.
///
/// Tests wait for `done` and then look for `passed`, so these IDs are the app's promise to them.
struct RunStatusStrip: View {
  /// What every ID in the strip starts with, like `usecase.send.asset`.
  let id: String
  let record: RunRecord?
  let startedAt: Date?
  let steps: Int
  /// What the strip says before a run.
  let idleText: String
  var isLoading = false

  var body: some View {
    if let record {
      StatusStrip(
        tone: record.outcome.tone,
        text: record.outcome.title,
        detail: [checkCount(record), record.outcome == .notRun ? nil : record.duration.asSeconds].compactMap { $0 }.joined(separator: " · "),
        textID: "\(id).\(record.outcome.rawValue)"
      )
      .accessibilityIdentifier("\(id).done")
    } else if let startedAt {
      TimelineView(.periodic(from: startedAt, by: 1)) { timeline in
        let seconds = "\(max(0, Int(timeline.date.timeIntervalSince(startedAt)))) s"
        StatusStrip(tone: .running, text: "Running", detail: steps == 0 ? seconds : "Step \(steps) · \(seconds)")
      }
      .accessibilityIdentifier("\(id).running")
    } else if isLoading {
      StatusStrip(tone: .neutral, text: "Loading the wallet")
        .accessibilityIdentifier("\(id).loading")
    } else {
      StatusStrip(tone: .neutral, text: idleText)
        .accessibilityIdentifier("\(id).idle")
    }
  }

  private func checkCount(_ record: RunRecord) -> String? {
    switch record.checks.count {
    case 0: return nil
    case 1: return "1 check"
    default: return "\(record.checks.count) checks"
    }
  }
}
