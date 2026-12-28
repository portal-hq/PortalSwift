//
//  UseCaseScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

struct UseCaseScreen: View {
  @StateObject private var model: UseCaseViewModel
  @State private var isShowingKeys = false
  @EnvironmentObject private var visibility: LogVisibility
  @Environment(\.openURL) private var openURL

  init(model: @autoclosure @escaping () -> UseCaseViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  private var id: String { "usecase.\(model.entry.id)" }

  var body: some View {
    AppScreen(title: model.groupTitle) {
      BackButton()
    } pinned: {
      statusStrip
    } content: {
      ScreenTitle(title: model.entry.title, subtitle: model.entry.summary)
      requirements
      if !model.entry.inputs.isEmpty { inputs }
      action
      if !model.steps.isEmpty { StepsCard(steps: model.steps, id: id) }
      if let record = model.record {
        ResultCard(record: record, log: model.log, id: id)
        if !model.ejectedKeys.isEmpty {
          Button("Show private keys") { isShowingKeys = true }
            .buttonStyle(SecondaryButtonStyle())
            .accessibilityIdentifier("\(id).keys")
        }
        HStack(spacing: PortalSpace.m) {
          if let page = model.transactionPage {
            Button("Open in explorer") { openURL(page) }.accessibilityIdentifier("\(id).explorer")
          }
          Button("Share run") { model.share(visibility.choice) }.accessibilityIdentifier("\(id).share")
        }
        .buttonStyle(SecondaryButtonStyle())
      } else if !model.isRunning, let last = model.lastRun {
        lastRun(last)
      }
      if let problem = model.problem {
        Notice(tone: .danger, title: "Couldn't write the file", message: problem)
      }
      source
    }
    .sheet(item: $model.fileToShare) { ShareSheet(file: $0) }
    .sheet(isPresented: $isShowingKeys) { PrivateKeySheet(keys: model.ejectedKeys) }
    .sheet(item: $model.missingSecret) { input in
      PasswordSheet { model.run(with: $0, for: input) }
    }
  }

  // MARK: - Status

  /// Tests wait for `done` and then look for `passed`, so these IDs are the app's promise to them.
  @ViewBuilder private var statusStrip: some View {
    if let record = model.record {
      StatusStrip(
        tone: record.outcome.tone,
        text: record.outcome.title,
        detail: [checkCount(record), record.outcome == .notRun ? nil : record.duration.asSeconds].compactMap { $0 }.joined(separator: " · "),
        textID: "\(id).\(record.outcome.rawValue)"
      )
      .accessibilityIdentifier("\(id).done")
    } else if let startedAt = model.startedAt {
      TimelineView(.periodic(from: startedAt, by: 1)) { timeline in
        let seconds = "\(max(0, Int(timeline.date.timeIntervalSince(startedAt)))) s"
        StatusStrip(tone: .running, text: "Running", detail: model.steps.isEmpty ? seconds : "Step \(model.steps.count) · \(seconds)")
      }
      .accessibilityIdentifier("\(id).running")
    } else if model.state.isLoading {
      StatusStrip(tone: .neutral, text: "Loading the wallet")
        .accessibilityIdentifier("\(id).loading")
    } else {
      StatusStrip(tone: .neutral, text: model.lockReason ?? "Ready")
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

  private var requirements: some View {
    HStack(spacing: PortalSpace.l) {
      ForEach(model.requirements, id: \.title) { requirement in
        HStack(spacing: 6) {
          StatusDot(tone: requirement.isMet ? .success : .attention, isFilled: requirement.isMet)
          Text(requirement.title).font(PortalFont.caption).foregroundColor(PortalColor.ink2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(requirement.isMet ? "Met" : "Not met")
      }
    }
  }

  // MARK: - Running

  private var inputs: some View {
    Card {
      ForEach(model.entry.inputs) { input in
        if input.id != model.entry.inputs.first?.id { RowDivider() }
        field(for: input).accessibilityIdentifier("\(id).input.\(input.name)")
      }
    }
    .disabled(model.isRunning)
  }

  @ViewBuilder private func field(for input: CatalogEntry.Input) -> some View {
    let value = Binding { model.inputs[input.name] ?? "" } set: { model.inputs[input.name] = $0 }
    switch input.type {
    case .network, .choice:
      ChoiceInputRow(label: input.title, options: model.options(for: input), selection: value)
    case .json:
      JSONInputRow(label: input.title, text: value)
    case .text, .secret, .address, .amount:
      TextInputRow(label: input.title, text: value, isSecret: input.type == .secret, isCode: [.address, .amount].contains(input.type))
    }
  }

  @ViewBuilder private var action: some View {
    if model.needsSignIn {
      Button("Sign in") { model.signIn() }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("\(id).signIn")
    } else if model.canStop {
      Button(model.isStopping ? "Stopping…" : "Stop after this step") { model.stop() }
        .buttonStyle(SecondaryButtonStyle())
        .disabled(model.isStopping)
        .accessibilityIdentifier("\(id).stop")
    } else {
      Button(model.record == nil ? "Run" : "Run again") { model.run() }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(!model.canRun)
        .accessibilityIdentifier("\(id).run")
    }
  }

  /// The way to an older result, which never looks like a new one.
  private func lastRun(_ record: RunRecord) -> some View {
    Card {
      Button { model.openLastRun() } label: {
        NavigationRow(title: "Last run", subtitle: record.startedAt.formatted(date: .abbreviated, time: .shortened)) {
          StatusBadge(tone: record.outcome.tone, text: record.outcome.title)
        }
      }
      .accessibilityIdentifier("\(id).lastRun")
    }
  }

  // MARK: - Where the code is

  private var source: some View {
    Card {
      ForEach(model.entry.sdkCalls.ios, id: \.self) { call in
        KeyValueRow(label: "SDK call", value: call, isCode: true)
        RowDivider()
      }
      KeyValueRow(label: "Source file", value: model.entry.source.ios, isCode: true)
    }
  }
}
