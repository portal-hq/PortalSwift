import Foundation
import os.log

/// Controls the verbosity of the PortalSwift SDK logging output.
///
/// Each level includes everything above it in the hierarchy:
/// - `.none`  — **default**, no logs emitted.
/// - `.error` — only things that broke (failed transactions, network failures, binary crashes).
/// - `.warn`  — something is off but not broken (deprecated method usage, retry attempts, slow responses).
/// - `.info`  — normal operational milestones (signing started, share generated, connection established).
/// - `.debug` — everything, including internals (request/response payloads, timing, state transitions).
public enum PortalLogLevel: Int, Comparable, Sendable {
  /// No logs emitted. This is the default.
  case none = 0
  /// Only things that broke (failed transactions, network failures, binary crashes).
  case error = 1
  /// Something is off but not broken (deprecated method usage, retry attempts, slow responses).
  case warn = 2
  /// Normal operational milestones (signing started, share generated, connection established).
  case info = 3
  /// Everything, including internals (request/response payloads, timing, state transitions).
  case debug = 4

  public static func < (lhs: PortalLogLevel, rhs: PortalLogLevel) -> Bool {
    lhs.rawValue < rhs.rawValue
  }
}

/// One line logged by the SDK, as received by a handler set with `Portal.setLogHandler(level:_:)`.
public struct PortalLogEntry: Sendable {
  /// How severe the line is. Never `.none`.
  public let level: PortalLogLevel
  /// The text of the line.
  public let message: String
  /// When the line was logged.
  public let date: Date
  /// The part of the SDK that logged the line. Currently always `"General"`.
  public let category: String
}

/// Receives the SDK's log lines. See `Portal.setLogHandler(level:_:)`.
public typealias PortalLogHandler = @Sendable (PortalLogEntry) -> Void

protocol PortalLoggerProtocol {
  var logLevel: PortalLogLevel { get }
  func setLogLevel(_ level: PortalLogLevel)
  func debug(_ message: String)
  func info(_ message: String)
  func warn(_ message: String)
  func error(_ message: String)
}

class PortalLogger: PortalLoggerProtocol {
  static let shared = PortalLogger()

  private static let category = "General"

  private let osLog = OSLog(subsystem: "io.portalhq.ios", category: PortalLogger.category)
  private let lock = NSLock()
  private var _logLevel: PortalLogLevel = .none
  private var _sink: ((PortalLogLevel, String) -> Void)?
  private var _handler: PortalLogHandler?
  private var _handlerLevel: PortalLogLevel = .none

  private init() {}

  var logLevel: PortalLogLevel {
    lock.lock()
    defer { lock.unlock() }
    return _logLevel
  }

  /// Test seam: observes every message the SDK emits, before it reaches `os_log`.
  ///
  /// The sink sees messages at every level regardless of `logLevel`, which gates only the
  /// `os_log` output. That is deliberate: the sink exists so tests can assert that no code
  /// path ever logs a token, JWT, client session token or other secret, and a check that
  /// silently passed because a test forgot to raise the level would defeat its purpose.
  /// The closure is read under the lock and invoked outside it, so a sink that itself logs
  /// cannot deadlock. Tests install a recorder here and restore `nil` in `tearDown`.
  var sink: ((PortalLogLevel, String) -> Void)? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return _sink
    }
    set {
      lock.lock()
      defer { lock.unlock() }
      _sink = newValue
    }
  }

  func setLogLevel(_ level: PortalLogLevel) {
    lock.lock()
    defer { lock.unlock() }
    _logLevel = level
  }

  /// Installs the host app's log handler, or removes it when `handler` is `nil`.
  ///
  /// The handler has its own level because `logLevel` goes back to `.none` every time a
  /// `Portal` is created, which would otherwise silence the handler at each sign-in.
  func setHandler(level: PortalLogLevel, _ handler: PortalLogHandler?) {
    lock.lock()
    defer { lock.unlock() }
    _handler = handler
    _handlerLevel = level
  }

  func debug(_ message: String) {
    forward(.debug, message)
    guard logLevel >= .debug else { return }
    os_log("%{public}@", log: osLog, type: .debug, message)
  }

  func info(_ message: String) {
    forward(.info, message)
    guard logLevel >= .info else { return }
    os_log("%{public}@", log: osLog, type: .info, message)
  }

  func warn(_ message: String) {
    forward(.warn, message)
    guard logLevel >= .warn else { return }
    os_log("%{public}@", log: osLog, type: .default, message)
  }

  func error(_ message: String) {
    forward(.error, message)
    guard logLevel >= .error else { return }
    os_log("%{public}@", log: osLog, type: .error, message)
  }

  /// Hands `message` to the installed sink and to the host app's handler, if any, outside the lock.
  private func forward(_ level: PortalLogLevel, _ message: String) {
    lock.lock()
    let sink = _sink
    let handler = _handlerLevel >= level ? _handler : nil
    lock.unlock()

    sink?(level, message)
    handler?(PortalLogEntry(level: level, message: message, date: Date(), category: PortalLogger.category))
  }
}
