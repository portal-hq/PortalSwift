//
//  AppRouter.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Where the app can go from Home.
enum Route: Hashable {
  case group(String)
  case useCase(String)
  /// A run that has ended.
  case run(UUID)
  /// The use case of a run, with the inputs it had.
  case rerun(UUID)
  case sanity
  /// A run of a suite, while it goes on or after it.
  case suiteRun(UUID)
  case wallet
  case settings
  /// Signing in with Portal itself.
  case clientAuth
}

extension Route {
  /// A screen by its name, as a launch option gives it.
  init?(screen name: String) {
    switch name {
    case "wallet": self = .wallet
    case "sanity": self = .sanity
    case "settings": self = .settings
    case "clientAuth": self = .clientAuth
    default: return nil
    }
  }
}

/// Owns moving between screens. View models say where to go, and never build a screen.
@MainActor
final class AppRouter: ObservableObject {
  enum Root { case signIn, home }

  @Published var path: [Route] = []
  @Published private(set) var root = Root.signIn
  /// The log opens on top of any screen, and closing it leaves that screen as it was.
  @Published var isShowingLogs = false

  func show(_ root: Root) {
    path = []
    self.root = root
  }

  func open(_ route: Route) {
    path.append(route)
  }
}
