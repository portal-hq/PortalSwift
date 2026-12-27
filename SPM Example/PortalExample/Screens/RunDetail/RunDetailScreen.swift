//
//  RunDetailScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

struct RunDetailScreen: View {
  @StateObject private var model: RunDetailViewModel
  @EnvironmentObject private var visibility: LogVisibility

  init(model: @autoclosure @escaping () -> RunDetailViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  private var subtitle: String {
    let started = model.record.startedAt.formatted(date: .abbreviated, time: .shortened)
    return "\(started) · \(model.record.outcome.title) after \(model.record.duration.asSeconds)"
  }

  var body: some View {
    AppScreen {
      ScreenTitle(title: model.title, subtitle: subtitle)
      card("Config", model.record.config.rows(showingSensitive: visibility.choice.showsSensitive))
      if !model.inputs.isEmpty { card("Inputs", model.inputs) }
      if !model.record.steps.isEmpty { StepsCard(steps: model.record.steps, id: "run") }
      ResultCard(record: model.record, log: model.log, id: "run")
      if let problem = model.problem {
        Notice(tone: .danger, title: "Couldn't write the file", message: problem)
      }
      HStack(spacing: PortalSpace.m) {
        Button("Run again") { model.runAgain() }
          .buttonStyle(SecondaryButtonStyle())
          .accessibilityIdentifier("run.rerun")
        Button("Share run") { model.share(visibility.choice) }
          .buttonStyle(SecondaryButtonStyle())
          .accessibilityIdentifier("run.share")
      }
    }
    .task { await model.load() }
    .sheet(item: $model.fileToShare) { ShareSheet(file: $0) }
  }

  private func card(_ title: String, _ rows: [(label: String, value: String)]) -> some View {
    Card {
      CardTitle(text: title)
      ForEach(rows, id: \.label) { row in
        RowDivider()
        KeyValueRow(label: row.label, value: row.value)
      }
    }
  }
}
