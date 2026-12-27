//
//  SDKLogs.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Brings the SDK's own log lines into the app's log, so they can be read on a phone that isn't
/// connected to a debugger.
enum SDKLogs {
  /// Call it before creating a `Portal`, so no line is missed. A second call replaces the first.
  static func send(to log: AppLog, upTo level: LogLevel) {
    // docs:start log-handler
    Portal.setLogHandler(level: level.inSDK) { line in
      // The SDK waits for this to return, so it only hands the line over.
      log.write(LogLevel(line.level), .sdk, line.message, at: line.date)
    }
    // docs:end log-handler
  }
}

extension LogLevel {
  var inSDK: PortalLogLevel {
    switch self {
    case .none: return .none
    case .error: return .error
    case .warn: return .warn
    case .info: return .info
    case .debug: return .debug
    }
  }

  init(_ level: PortalLogLevel) {
    switch level {
    case .none: self = .none
    case .error: self = .error
    case .warn: self = .warn
    case .info: self = .info
    case .debug: self = .debug
    @unknown default: self = .debug
    }
  }
}
