//
//  LogVisibility.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// The two switches that decide what is shown of a result or a log, on screen and in shared files.
/// They start off at every launch.
@MainActor
final class LogVisibility: ObservableObject {
  struct Choice: Equatable {
    var showsSensitive = false
    var showsSDKDebug = false

    func includes(_ entry: LogEntry) -> Bool {
      showsSDKDebug || !(entry.source == .sdk && entry.level == .debug)
    }
  }

  @Published var choice = Choice()
}

extension LogEntry.Source {
  var title: String {
    switch self {
    case .app: return "App"
    case .useCase: return "Use case"
    case .sdk: return "SDK"
    case .system: return "System"
    }
  }
}
