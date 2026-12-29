//
//  LogsScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// The log on top of whatever screen it was opened from.
struct LogsScreen: View {
  @StateObject private var model: LogsViewModel
  @State private var isShowingNetwork = false

  init(model: @autoclosure @escaping () -> LogsViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    NavigationStack {
      list.navigationDestination(for: Int.self) { id in
        if let entry = model.entry(id) { LogDetailScreen(entry: entry, model: model) }
      }
    }
    .sheet(item: $model.fileToShare) { ShareSheet(file: $0) }
    // The screen below may still have the keyboard open.
    .onAppear { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
  }

  private var list: some View {
    AppScreen(title: "Logs") {
      Button("Close") { model.done() }
        .buttonStyle(LinkButtonStyle())
        .accessibilityIdentifier("logs.close")
    } trailing: {
      Button("Share") { model.share() }
        .buttonStyle(LinkButtonStyle())
        .accessibilityIdentifier("logs.share")
    } pinned: {} content: {
      SearchField(prompt: "Filter by text", text: $model.search)
        .accessibilityIdentifier("logs.search")
      SegmentedControl(
        options: [(nil, "All", "logs.level.all")] + [LogLevel.error, .warn, .info, .debug].map { ($0, $0.rawValue.capitalized, "logs.level.\($0)") },
        selection: $model.level
      )
      Card {
        LogSwitches(visibility: model.visibility)
        RowDivider()
        ChoiceInputRow(label: "Source", options: LogEntry.Source.options, selection: source)
          .accessibilityIdentifier("logs.source")
      }
      if let problem = model.problem {
        Notice(tone: .danger, title: "Couldn't write the file", message: problem)
      }
      // Above the list, because that one can have thousands of lines.
      HStack(spacing: PortalSpace.m) {
        Button("Save all") { model.saveAll() }
          .buttonStyle(SecondaryButtonStyle())
          .accessibilityIdentifier("logs.saveAll")
        Button("Clear logs") { model.clear() }
          .buttonStyle(SecondaryButtonStyle(isDestructive: true))
          .accessibilityIdentifier("logs.clear")
      }
      Button("Network console") { isShowingNetwork = true }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("logs.networkConsole")
      LogList(entries: model.rows)
    }
    .sheet(isPresented: $isShowingNetwork) { NetworkConsole() }
  }

  /// The menu works with text, and "all sources" is no source at all.
  private var source: Binding<String> {
    Binding { model.source?.rawValue ?? "" } set: { model.source = LogEntry.Source(rawValue: $0) }
  }
}

/// The two switches. The log and the detail of a line both have them.
struct LogSwitches: View {
  @ObservedObject var visibility: LogVisibility
  @EnvironmentObject private var settings: AppSettings

  var body: some View {
    VStack(spacing: 0) {
      ToggleRow(title: "Show sensitive data", isOn: $visibility.choice.showsSensitive)
        .accessibilityIdentifier("logs.showSensitive")
      RowDivider()
      ToggleRow(title: "Show SDK debug lines", isOn: $visibility.choice.showsSDKDebug)
        .accessibilityIdentifier("logs.showSdkDebug")
      if visibility.choice.showsSDKDebug, settings.options.logLevel != .debug {
        HStack {
          Text("The SDK sends no debug lines at this log level.")
            .font(PortalFont.caption)
            .foregroundColor(PortalColor.muted)
          Spacer()
          Button("Turn on") { settings.set(\.logLevel, to: .debug) }
            .buttonStyle(LinkButtonStyle())
            .accessibilityIdentifier("logs.recordDebug")
        }
        .padding(.horizontal, PortalSpace.l)
      }
    }
  }
}

/// Lines of the log in a card. Tapping one opens it.
private struct LogList: View {
  let entries: [LogEntry]

  var body: some View {
    if entries.isEmpty {
      Text("No lines to show.")
        .font(PortalFont.row)
        .foregroundColor(PortalColor.muted)
        .frame(maxWidth: .infinity, minHeight: PortalSize.touchTarget)
        .accessibilityIdentifier("logs.empty")
    }
    LazyVStack(spacing: 0) {
      ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
        NavigationLink(value: entry.id) {
          LogRow(entry: entry).padding(.horizontal, PortalSpace.l).padding(.vertical, PortalSpace.s)
        }
        .overlay(alignment: .bottom) { RowDivider() }
        .accessibilityIdentifier("logs.row.\(index + 1)")
      }
    }
    .modifier(CardBox())
  }
}

/// One line: when, how severe, who wrote it, and what it says.
struct LogRow: View {
  let entry: LogEntry
  @EnvironmentObject private var visibility: LogVisibility

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: PortalSpace.m) {
        Text(entry.date, format: LogRow.time).foregroundColor(PortalColor.faint)
        Text(entry.level.rawValue.capitalized).font(PortalFont.captionStrong).foregroundColor(levelColor)
        Spacer()
        Text(entry.source.title).foregroundColor(PortalColor.faint)
      }
      .font(PortalFont.caption)
      Text(entry.message.text(showingSensitive: visibility.choice.showsSensitive).prefix(300))
        .font(PortalFont.row)
        .foregroundColor(PortalColor.ink)
        .lineLimit(3)
        .multilineTextAlignment(.leading)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  private var levelColor: Color { entry.level.tone == .neutral ? PortalColor.muted : entry.level.tone.color }

  /// `10:41:06.412`
  static let time = Date.VerbatimFormatStyle(
    format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits).\(secondFraction: .fractional(3))",
    timeZone: .current,
    calendar: .current
  )
}

extension LogLevel {
  var tone: Tone {
    switch self {
    case .error: return .danger
    case .warn: return .attention
    case .none, .info, .debug: return .neutral
    }
  }
}

private extension LogEntry.Source {
  static var options: [ChoiceInputRow.Option] {
    [.init(value: "", title: "All sources")] + allCases.map { .init(value: $0.rawValue, title: $0.title) }
  }
}
