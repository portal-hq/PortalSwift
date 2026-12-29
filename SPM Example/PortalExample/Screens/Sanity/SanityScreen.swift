//
//  SanityScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

struct SanityScreen: View {
  @StateObject private var model: SanityViewModel
  @EnvironmentObject private var settings: AppSettings

  init(model: @autoclosure @escaping () -> SanityViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    AppScreen {
      ScreenTitle(title: "Sanity run", subtitle: "Runs the same use cases you can run by hand.")
      Card {
        ForEach(SanityViewModel.suites, id: \.suite) { suite, summary in
          if suite != SanityViewModel.suites.first?.suite { RowDivider() }
          SelectRow(title: suite.title, subtitle: summary, isSelected: model.suite == suite) { model.suite = suite }
            .disabled(suite == .mainnet)
            .accessibilityIdentifier("sanity.suite.\(suite.rawValue)")
        }
      }
      .disabled(model.isRunning)
      Card {
        KeyValueRow(label: "Environment", value: settings.options.environment.title)
        RowDivider()
        KeyValueRow(label: "Backups", value: settings.options.backupMode.title)
        RowDivider()
        KeyValueRow(label: "SDK options", value: settings.options.enabledSDKOptions)
        RowDivider()
        KeyValueRow(label: "Users", value: "New ones for this run")
        RowDivider()
        KeyValueRow(label: "Device", value: "\(model.device.name), iOS \(model.device.osVersion)")
      }
      Button(model.isRunning ? "A suite is running" : "Start run") { model.start() }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(model.isRunning)
        .accessibilityIdentifier("sanity.start")
      if !model.runs.isEmpty {
        SectionTitle(text: "Past runs")
        pastRuns
      }
    }
    .sheet(isPresented: $model.isAskingToSignOut) {
      SignOutSheet { model.startNow() }
    }
  }

  private var pastRuns: some View {
    Card {
      ForEach(Array(model.runs.enumerated()), id: \.element.id) { index, run in
        if index > 0 { RowDivider() }
        Button { model.open(run) } label: { PastRunRow(run: run) }
          .accessibilityIdentifier("sanity.run.\(index + 1)")
      }
    }
  }
}

private struct PastRunRow: View {
  @ObservedObject var run: SuiteRun

  var body: some View {
    NavigationRow(
      title: run.suite.title,
      subtitle: "\(run.startedAt.formatted(date: .abbreviated, time: .shortened)), \(run.cases.count) cases"
    ) {
      if run.isInterrupted {
        StatusBadge(tone: .attention, text: "Interrupted")
      } else if run.isRunning {
        StatusBadge(tone: .running, text: "Running")
      } else {
        StatusBadge(tone: run.tone, text: run.summary)
      }
    }
  }
}
