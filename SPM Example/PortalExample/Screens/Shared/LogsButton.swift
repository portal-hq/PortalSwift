//
//  LogsButton.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// Opens the log on top of any screen.
struct LogsButton: View {
  @EnvironmentObject private var router: AppRouter

  var body: some View {
    Button("Logs") { router.isShowingLogs = true }
      .buttonStyle(LinkButtonStyle())
      .accessibilityIdentifier("nav.logs")
  }
}
