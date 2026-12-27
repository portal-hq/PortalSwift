//
//  SuiteRunScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// Shows a suite case by case while it runs, and sorts the cases by result once it has ended.
struct SuiteRunScreen: View {
  @StateObject private var model: SuiteRunViewModel
  @EnvironmentObject private var visibility: LogVisibility

  init(model: @autoclosure @escaping () -> SuiteRunViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  private var run: SuiteRun { model.run }

  var body: some View {
    AppScreen {
      BackButton()
    } pinned: {
      statusStrip
    } content: {
      ScreenTitle(title: "\(run.suite.title) suite", subtitle: run.startedAt.formatted(date: .abbreviated, time: .shortened))
      if run.endedAt == nil { progress } else { report }
    }
    .sheet(item: $model.fileToShare) { ShareSheet(file: $0) }
  }

  @ViewBuilder private var statusStrip: some View {
    if run.endedAt != nil {
      StatusStrip(tone: run.tone, text: run.summary, detail: run.duration.asSeconds, textID: "sanity.\(run.results.first?.outcome.rawValue ?? "")")
        .accessibilityIdentifier("sanity.done")
    } else {
      TimelineView(.periodic(from: run.startedAt, by: 1)) { _ in
        StatusStrip(tone: .running, text: "\(run.finished) of \(run.cases.count) cases", detail: "\(Int(run.duration)) s")
      }
      .accessibilityIdentifier("sanity.running")
    }
  }

  // MARK: - While it runs

  @ViewBuilder private var progress: some View {
    ProgressView(value: Double(run.finished), total: Double(max(run.cases.count, 1)))
      .tint(PortalColor.accent)
      .accessibilityIdentifier("sanity.progress")
    ForEach(model.parts, id: \.title) { part in
      SectionTitle(text: part.title)
      Card {
        ForEach(part.cases) { test in
          if test.id != part.cases.first?.id { RowDivider() }
          StepRow(title: test.entry.title, state: test.progress, detail: test.detail)
            .accessibilityIdentifier("sanity.case.\(test.entry.id)")
        }
      }
    }
    Button(run.isStopping ? "Stopping…" : "Stop after this case") { run.stop() }
      .buttonStyle(SecondaryButtonStyle(isDestructive: true))
      .disabled(run.isStopping)
      .accessibilityIdentifier("sanity.stop")
  }

  // MARK: - Once it has ended

  @ViewBuilder private var report: some View {
    ForEach(run.results, id: \.outcome) { outcome, cases in
      SectionTitle(text: "\(outcome.title) (\(cases.count))")
      Card {
        ForEach(cases) { test in
          if test.id != cases.first?.id { RowDivider() }
          Button { model.open(test) } label: {
            NavigationRow(
              title: test.entry.title,
              subtitle: test.reason?.text(showingSensitive: visibility.choice.showsSensitive) ?? test.part,
              hasArrow: test.record != nil
            ) {
              if let duration = test.record?.duration {
                Text(duration.asSeconds).font(PortalFont.caption).foregroundColor(PortalColor.muted)
              }
            }
          }
          .disabled(test.record == nil)
          .accessibilityIdentifier("sanity.report.case.\(test.entry.id)")
        }
      }
    }
    if let problem = model.problem {
      Notice(tone: .danger, title: "Couldn't write the file", message: problem)
    }
    Button("Share report") { model.share(visibility.choice) }
      .buttonStyle(SecondaryButtonStyle())
      .accessibilityIdentifier("sanity.report.share")
  }
}

private extension SuiteCase {
  var progress: StepRow.Progress {
    switch (state, outcome) {
    case (.running, _): return .running
    case (_, .passed): return .done
    case (_, .failed), (_, .crashed): return .failed
    default: return .waiting
    }
  }

  var detail: String {
    if case .running = state { return "Running" }
    guard let outcome else { return "" }
    return outcome == .passed ? record?.duration.asSeconds ?? "" : outcome.title
  }
}
