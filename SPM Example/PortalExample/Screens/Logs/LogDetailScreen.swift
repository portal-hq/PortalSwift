//
//  LogDetailScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI
import UIKit

/// One line of the log in full.
struct LogDetailScreen: View {
  let entry: LogEntry
  let model: LogsViewModel
  @EnvironmentObject private var visibility: LogVisibility

  private var message: String { entry.message.text(showingSensitive: visibility.choice.showsSensitive) }

  var body: some View {
    AppScreen(title: "Log entry") {
      BackButton()
    } trailing: {} pinned: {} content: {
      Card {
        KeyValueRow(label: "Time", value: entry.date.formatted(LogRow.time))
        RowDivider()
        NavigationRow(title: "Level", hasArrow: false) { StatusBadge(tone: entry.level.tone, text: entry.level.rawValue.capitalized) }
        RowDivider()
        KeyValueRow(label: "Source", value: entry.source.title)
        if let run = entry.run {
          RowDivider()
          KeyValueRow(label: "Use case", value: run.useCaseID, isCode: true)
          if model.canOpen(run) {
            RowDivider()
            Button { model.open(run) } label: {
              NavigationRow(title: "Run") { Text("Open run").font(PortalFont.rowStrong).foregroundColor(PortalColor.accentText) }
            }
            .accessibilityIdentifier("logs.detail.openRun")
          }
        }
      }
      Card {
        CardTitle(text: "Message")
        Text(message)
          .font(PortalFont.code)
          .foregroundColor(PortalColor.ink2)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding([.horizontal, .bottom], PortalSpace.l)
          .accessibilityIdentifier("logs.detail.message")
      }
      Card { LogSwitches(visibility: visibility) }
      HStack(spacing: PortalSpace.m) {
        Button("Copy") { UIPasteboard.general.string = message }
          .buttonStyle(SecondaryButtonStyle())
          .accessibilityIdentifier("logs.detail.copy")
        Button("Share entry") { model.share([entry]) }
          .buttonStyle(SecondaryButtonStyle())
          .accessibilityIdentifier("logs.detail.share")
      }
    }
  }
}
