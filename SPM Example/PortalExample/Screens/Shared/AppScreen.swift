//
//  AppScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// Every screen of the app: the shared layout, with the band that says which environment and
/// backup mode are in use.
struct AppScreen<Leading: View, Trailing: View, Pinned: View, Content: View>: View {
  @EnvironmentObject private var settings: AppSettings

  var title = ""
  var showsLogo = false
  @ViewBuilder var leading: Leading
  @ViewBuilder var trailing: Trailing
  @ViewBuilder var pinned: Pinned
  @ViewBuilder var content: Content

  var body: some View {
    let options = settings.options
    ScreenLayout(
      bandText: "\(options.environment.title) · \(options.backupMode.title) backups",
      bandColor: options.environment.bandColor,
      title: title,
      showsLogo: showsLogo,
      leading: { leading },
      trailing: { trailing },
      pinned: { pinned },
      content: { content }
    )
  }
}

extension AppScreen where Trailing == LogsButton {
  /// A screen from which the log can be opened. That is every screen outside the log itself.
  init(
    title: String = "",
    showsLogo: Bool = false,
    @ViewBuilder leading: () -> Leading,
    @ViewBuilder pinned: () -> Pinned,
    @ViewBuilder content: () -> Content
  ) {
    self.init(title: title, showsLogo: showsLogo, leading: leading, trailing: { LogsButton() }, pinned: pinned, content: content)
  }
}

extension AppScreen where Leading == BackButton, Trailing == LogsButton, Pinned == EmptyView {
  /// The same, with a back button and nothing pinned.
  init(title: String = "", @ViewBuilder content: () -> Content) {
    self.init(title: title, leading: { BackButton() }, pinned: {}, content: content)
  }
}

extension PortalEnvironment {
  var title: String { rawValue.capitalized }

  var bandColor: Color {
    switch self {
    case .production: return PortalColor.bandProd
    case .staging: return PortalColor.bandStaging
    case .local: return PortalColor.bandLocal
    }
  }
}

extension BackupMode {
  var title: String {
    switch self {
    case .selfManaged: return "Self-managed"
    case .portalManaged: return "Portal-managed"
    }
  }
}

extension RunOutcome {
  var tone: Tone {
    switch self {
    case .passed: return .success
    case .failed, .crashed: return .danger
    case .blocked: return .attention
    case .stopped, .notRun: return .neutral
    }
  }
}
