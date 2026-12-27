//
//  StepsCard.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// The steps of a flow, each with how it went.
struct StepsCard: View {
  let steps: [RunStep]
  /// What every ID in the card starts with.
  let id: String

  var body: some View {
    Card {
      CardTitle(text: "Steps")
      ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
        RowDivider()
        StepRow(title: step.name, state: step.progress, detail: step.outcome == nil ? "Running" : step.duration.asSeconds)
          .accessibilityIdentifier("\(id).step.\(index + 1)")
      }
    }
  }
}

private extension RunStep {
  var progress: StepRow.Progress {
    switch outcome {
    case nil: return .running
    case .passed: return .done
    default: return .failed
    }
  }
}
