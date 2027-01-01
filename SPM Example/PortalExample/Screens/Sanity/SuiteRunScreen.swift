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
      if run.hasEnded { report } else { progress }
    }
    .sheet(item: $model.fileToShare) { ShareSheet(file: $0) }
  }

  @ViewBuilder private var statusStrip: some View {
    if run.hasEnded {
      StatusStrip(tone: run.tone, text: run.summary, detail: run.duration.asSeconds, textID: "sanity.\(run.results.first?.outcome.rawValue ?? "")")
        .accessibilityIdentifier("sanity.done")
    } else if run.isInterrupted {
      StatusStrip(tone: .attention, text: "Interrupted", detail: "\(run.finished) of \(run.cases.count) cases")
        .accessibilityIdentifier("sanity.interrupted")
    } else if run.pause != nil {
      StatusStrip(tone: .attention, text: "Paused", detail: "\(run.finished) of \(run.cases.count) cases")
        .accessibilityIdentifier("sanity.paused")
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
    if let pause = run.pause { PauseCard(pause: pause, typed: $model.typed) { model.continuePaused(pause) } }
    if run.isInterrupted { interrupted }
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
    if run.isRunning {
      Button(run.isStopping ? "Stopping…" : "Stop after this case") { run.stop() }
        .buttonStyle(SecondaryButtonStyle(isDestructive: true))
        .disabled(run.isStopping)
        .accessibilityIdentifier("sanity.stop")
    }
  }

  @ViewBuilder private var interrupted: some View {
    if model.canGoOn {
      Notice(
        tone: .attention, title: "The app closed during this suite",
        message: "A case that was running counts as crashed. The rest goes on with new users."
      )
      Button("Continue") { model.goOn() }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("sanity.continue")
    } else {
      Notice(
        tone: .attention, title: "This suite can't go on",
        message: "Another suite is running, or the app's settings or version have changed since. Start it again."
      )
    }
  }

  // MARK: - Once it has ended

  @ViewBuilder private var report: some View {
    ForEach(run.results) { result in
      SectionTitle(text: "\(result.title) (\(result.cases.count))")
      Card {
        ForEach(result.cases) { test in
          if test.id != result.cases.first?.id { RowDivider() }
          Button { model.open(test) } label: {
            NavigationRow(
              title: test.entry.title,
              subtitle: test.ending?.reason?.text(showingSensitive: visibility.choice.showsSensitive) ?? test.part,
              hasArrow: model.canOpen(test)
            ) {
              if let duration = test.ending?.duration {
                Text(duration.asSeconds).font(PortalFont.caption).foregroundColor(PortalColor.muted)
              }
            }
          }
          .disabled(!model.canOpen(test))
          .accessibilityIdentifier("sanity.report.case.\(test.entry.id)")
        }
      }
    }
    if let problem = model.problem {
      Notice(tone: .danger, title: "Couldn't write the file", message: problem)
    }
    HStack(spacing: PortalSpace.m) {
      if model.canRunFailuresAgain {
        Button("Run failed again") { model.runFailuresAgain() }
          .buttonStyle(SecondaryButtonStyle())
          .accessibilityIdentifier("sanity.report.rerunFailed")
      }
      Button("Share report") { model.share(visibility.choice) }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("sanity.report.share")
    }
  }
}

/// The suite waits here until the person has read what they have to do.
private struct PauseCard: View {
  let pause: SuiteRun.Pause
  @Binding var typed: String
  let goOn: () -> Void

  private var isReady: Bool { pause.person.types == nil || !typed.trimmingCharacters(in: .whitespaces).isEmpty }

  var body: some View {
    Card {
      HStack {
        CardTitle(text: pause.entry.title)
        Spacer()
        StatusBadge(tone: .attention, text: "Paused").padding(.trailing, PortalSpace.l)
      }
      VStack(spacing: PortalSpace.m) {
        Notice(tone: .attention, title: "Waiting for you", message: "Tap Continue to start it. \(pause.person.does)")
        if let name = pause.person.types {
          LabeledField(label: name.asLabel, text: $typed, id: "sanity.pause.input")
        }
      }
      .padding(PortalSpace.l)
    }
    HStack(spacing: PortalSpace.m) {
      Button("Continue", action: goOn)
        .buttonStyle(PrimaryButtonStyle())
        .disabled(!isReady)
        .accessibilityIdentifier("sanity.pause.continue")
      Button("Skip this case") { pause.answer(.skip) }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("sanity.pause.skip")
    }
  }
}

private extension SuiteCase {
  var progress: StepRow.Progress {
    switch outcome {
    case nil: return isRunning ? .running : .waiting
    case .passed, .flaky: return .done
    case .failed, .crashed: return .failed
    default: return .waiting
    }
  }

  var detail: String {
    guard let ending else { return isRunning ? "Running" : "" }
    return ending.outcome == .passed ? ending.duration?.asSeconds ?? "" : ending.outcome.title
  }
}
