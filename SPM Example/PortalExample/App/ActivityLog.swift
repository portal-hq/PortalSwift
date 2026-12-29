//
//  ActivityLog.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Combine
import UIKit

/// Writes what the person does and what state the app is in, so a log can be followed without
/// having seen the screen. It only watches, so no screen has to know about it.
@MainActor
final class ActivityLog {
  private let log: AppLog
  private var subscriptions: Set<AnyCancellable> = []
  private var wasInBackground = false
  private lazy var freezeWatch = FreezeWatch { [log] duration in
    log.write(.warn, .system, "The main thread was blocked for \(duration.asSeconds)")
  }

  init(log: AppLog) {
    self.log = log
  }

  func start(settings: AppSettings, router: AppRouter, session: SessionStore, connection: PortalConnection, build: BuildInfo) {
    let device = DeviceInfo.current
    let changed = build.sdkHasUncommittedChanges ? ", with uncommitted changes" : ""
    write("Opened on \(device.name), iOS \(device.osVersion)")
    write("SDK \(build.sdkVersion) at \(build.sdkCommit)\(changed), \(build.buildType) build \(build.appBuild)")

    follow(settings.$options.scan((nil, nil)) { ($0.1, $1) }) { [weak self] in self?.optionsChanged(from: $0, to: $1) }
    follow(router.$root.combineLatest(router.$path, router.$isShowingLogs).map(Self.screen).removeDuplicates()) { [weak self] in
      self?.write("Screen: \($0)")
    }
    follow(session.$signIn.map(Self.account).removeDuplicates()) { [weak self] in self?.write($0) }
    follow(connection.$wallet.filter(\.isLoaded)) { [weak self] in self?.walletLoaded($0) }
    watchTheScene()
  }

  private func write(_ message: String, _ level: LogLevel = .info) {
    log.write(level, .app, message)
  }

  private func follow<Value>(_ changes: some Publisher<Value, Never>, _ write: @escaping (Value) -> Void) {
    changes.sink(receiveValue: write).store(in: &subscriptions)
  }

  private func optionsChanged(from old: AppOptions?, to new: AppOptions?) {
    guard case let .object(fields) = ResultTree(new as Any) else { return }
    let before = ResultTree(old as Any)
    let changed = fields.filter { before[$0.name] != $0.value }.map { "\($0.name): \($0.value.leafText ?? "")" }
    if !changed.isEmpty { write("Options: " + changed.joined(separator: ", ")) }
  }

  private static func account(_ user: SignedInUser?) -> String {
    guard let user else { return "Signed out" }
    let client = user.clientID.map { ", client ID: \($0)" } ?? ""
    return "Signed in\(user.isPortalUser ? " with Portal" : ""). username: \(user.name)\(client)"
  }

  private static func screen(_ root: AppRouter.Root, _ path: [Route], _ isShowingLogs: Bool) -> String {
    if isShowingLogs { return "Logs" }
    switch path.last {
    case let .group(id): return "group \(id)"
    case let .useCase(id): return id
    case .run: return "Run detail"
    case .rerun: return "a use case, to run it again"
    case .sanity: return "Sanity"
    case .suiteRun: return "a suite"
    case .wallet: return "Wallet"
    case .settings: return "Settings"
    case .clientAuth: return "Portal sign-in"
    case nil: return root == .signIn ? "Sign in" : "Home"
    }
  }

  private func walletLoaded(_ wallet: WalletState) {
    if let problem = wallet.problem {
      write("Couldn't load the wallet. \(problem.displayType): \(problem.displayMessage)", .error)
    } else if wallet.addresses.isEmpty {
      write("This user has no wallet yet")
    } else {
      write("Wallet loaded with \(wallet.addresses.count) addresses, \(wallet.isOnDevice ? "on this device" : "not on this device")")
    }
  }

  private func watchTheScene() {
    let center = NotificationCenter.default
    follow(center.publisher(for: UIApplication.didEnterBackgroundNotification)) { [weak self] _ in
      self?.write("Went to the background")
      self?.wasInBackground = true
    }
    follow(center.publisher(for: UIApplication.willEnterForegroundNotification)) { [weak self] _ in
      // iOS sends this at launch too.
      if self?.wasInBackground == true { self?.write("Came back") }
    }
    #if DEBUG
      follow(center.publisher(for: UIApplication.didBecomeActiveNotification)) { [weak self] _ in self?.freezeWatch.start() }
      follow(center.publisher(for: UIApplication.willResignActiveNotification)) { [weak self] _ in self?.freezeWatch.stop() }
    #endif
  }
}
