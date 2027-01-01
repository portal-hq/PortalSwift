//
//  ActionBuilderScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

struct ActionBuilderScreen: View {
  @StateObject private var model: ActionBuilderViewModel

  init(model: @autoclosure @escaping () -> ActionBuilderViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    UseCaseScreen(model: model.useCase) {
      if model.hasPresets { presets }
    }
    .sheet(item: $model.review, onDismiss: model.cancel) { RealFundsSheet(spending: $0, onSend: model.sign) }
  }

  @ViewBuilder private var presets: some View {
    if let problem = model.problem {
      Notice(tone: .attention, title: "No presets", message: problem)
      Button("Try again") { Task { await model.load() } }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("builder.reload")
    } else {
      Card {
        ChoiceInputRow(label: "Preset", options: model.options, selection: $model.choice, placeholder: model.isLoading ? "Loading…" : "Choose one")
          .accessibilityIdentifier("builder.preset")
      }
      .disabled(model.presets.isEmpty)
    }
  }
}
