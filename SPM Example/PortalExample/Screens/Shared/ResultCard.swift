//
//  ResultCard.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// The result of a run: a readable summary, the same data as JSON, or what was logged meanwhile.
struct ResultCard: View {
  private enum Tab: String, CaseIterable { case summary, json, log }

  let record: RunRecord
  let log: [LogEntry]
  /// The use case's ID, which every ID in the card starts with.
  let id: String
  @State private var tab = Tab.summary
  @EnvironmentObject private var visibility: LogVisibility

  var body: some View {
    Card {
      CardTitle(text: "Result")
      SegmentedControl(
        options: [
          (Tab.summary, "Summary", "\(id).tab.summary"), (Tab.json, "JSON", "\(id).tab.json"), (Tab.log, "Run log", "\(id).tab.log")
        ],
        selection: $tab
      )
      .padding(.horizontal, PortalSpace.l)
      .padding(.bottom, PortalSpace.m)

      switch tab {
      case .summary: summary
      case .json: json
      case .log: runLog
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("\(id).result")
  }

  @ViewBuilder private var summary: some View {
    if let reason = record.reason {
      Notice(tone: record.outcome.tone, title: record.outcome.title, message: shown(reason))
        .padding([.horizontal, .bottom], PortalSpace.l)
    }
    if !record.warnings.isEmpty {
      Notice(tone: .attention, title: record.warnings.count == 1 ? "1 warning" : "\(record.warnings.count) warnings", message: record.warnings.joined(separator: "\n"))
        .padding([.horizontal, .bottom], PortalSpace.l)
    }
    ForEach(record.summary, id: \.label) { row in
      RowDivider()
      KeyValueRow(label: row.label, value: shown(row.value), isCode: true, canCopy: true)
    }
    if let error = record.error {
      RowDivider()
      KeyValueRow(label: "Error type", value: error.type, isCode: true, canCopy: true)
    }
    ForEach(record.checks, id: \.name) { check in
      RowDivider()
      StepRow(title: check.name, state: check.passed ? .done : .failed, detail: "")
    }
  }

  private var json: some View {
    Text(record.json.map(shown) ?? "There is no result to show.")
      .font(PortalFont.code)
      .foregroundColor(PortalColor.ink2)
      .textSelection(.enabled)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding([.horizontal, .bottom], PortalSpace.l)
  }

  @ViewBuilder private var runLog: some View {
    let lines = log.filter(visibility.choice.includes)
    if lines.isEmpty {
      Text("Nothing was logged.").font(PortalFont.row).foregroundColor(PortalColor.muted).padding([.horizontal, .bottom], PortalSpace.l)
    }
    ForEach(lines) { entry in
      RowDivider()
      LogRow(entry: entry).padding(.horizontal, PortalSpace.l).padding(.vertical, PortalSpace.s)
    }
  }

  private func shown(_ text: MaskedText) -> String {
    text.text(showingSensitive: visibility.choice.showsSensitive)
  }
}
