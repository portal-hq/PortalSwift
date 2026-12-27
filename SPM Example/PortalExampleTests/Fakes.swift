//
//  Fakes.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

import Foundation
@testable import PortalExample
import PortalSwift

struct FakeUseCase: UseCase {
  var id = "test.case"
  let work: (RunContext) async throws -> UseCaseOutput

  func run(_ run: RunContext) async throws -> UseCaseOutput { try await work(run) }
}

/// Remembers the lines instead of saving them.
final class FakeLog: AppLog, @unchecked Sendable {
  private(set) var lines: [LogEntry] = []
  private var run: RunTag?

  func write(_ level: LogLevel, _ source: LogEntry.Source, _ message: String, at date: Date) {
    let text = MaskedText(parts: [.init(text: message, isSensitive: false)])
    lines.append(LogEntry(id: lines.count + 1, date: date, level: level, source: source, message: text, run: run))
  }

  func follow(_ run: RunTag?) { self.run = run }
  func entries(ofRun id: UUID) async -> [LogEntry] { lines.filter { $0.run?.id == id } }

  var texts: [String] { lines.map(\.message.hidden) }
}

struct FakeSigning: SigningCalls {
  var signature = "0x" + String(repeating: "ab", count: 65)
  var signer = "0x9c2f6a1b3e5d7c8f0a2b4c6d8e0f1a3b5c7d41be"
  var expectedSigner = "0x9C2F6a1b3e5d7c8f0a2b4c6d8e0f1a3b5c7d41BE"

  func personalSign(_: String, chainID _: String) async throws -> String { signature }
  func signer(of _: String, message _: String) async throws -> String { signer }
  func signingAddress(chainID _: String) async throws -> String { expectedSigner }
}

final class FakeStorage: SignInStorage {
  var saved: SavedSignIn?

  func load() -> SavedSignIn? { saved }
  func save(_ signIn: SavedSignIn) throws { saved = signIn }
  func clear() { saved = nil }
}

final class FakeConnection: PortalConnecting {
  private(set) var credentials: [PortalCredentialSource] = []
  private(set) var setups: [PortalSetup] = []
  private(set) var disconnects = 0

  func connect(with credential: PortalCredentialSource, setup: PortalSetup) throws {
    credentials.append(credential)
    setups.append(setup)
  }

  func disconnect() { disconnects += 1 }
}

struct FakeBackend: DemoBackend {
  var result: Swift.Result<UserResult, Error> = .success(.sample)

  func signUp(username _: String, isAccountAbstracted _: Bool) async throws -> UserResult { try result.get() }
  func signIn(username _: String) async throws -> UserResult { try result.get() }
}

@MainActor
final class FakeWallet: WalletStatus {
  @Published var wallet = WalletState()
  var updates: Published<WalletState>.Publisher { $wallet }
  private(set) var refreshes = 0

  func refreshWallet() async { refreshes += 1 }
}

@MainActor
final class FakeRunner: UseCaseRunning {
  var active: RunProgress?
  var record: RunRecord?
  private(set) var startedInputs: [String: String]?

  func start(_ entry: CatalogEntry, inputs: [String: String]) -> RunProgress {
    startedInputs = inputs
    let progress = RunProgress(useCaseID: entry.id)
    active = progress
    return progress
  }

  func activeRun(of _: String) -> RunProgress? { active }
  func lastRecord(of _: String) -> RunRecord? { record }
}

extension UserResult {
  static let sample = UserResult(clientApiKey: "client-key-123456", clientId: "client", exchangeUserId: "42", username: "ada")
}

extension AppState {
  static let ready = AppState(account: .demoUser, hasWallet: true, isWalletOnDevice: true)
}

extension ConfigSnapshot {
  static let sample = ConfigSnapshot(
    options: AppOptions(),
    signIn: "demoUser",
    isAccountAbstracted: false,
    build: BuildInfo(
      sdkVersion: "1", sdkCommit: "c", sdkBranch: "b", sdkHasUncommittedChanges: false,
      sdkSource: "local", buildType: "debug", appBuild: "1"
    ),
    device: DeviceInfo(name: "iPhone", model: "iPhone", osVersion: "26")
  )
}

extension RunRecord {
  static func sample(_ outcome: RunOutcome) -> RunRecord {
    RunRecord(
      id: UUID(), useCaseID: "test.case", startedAt: Date(), duration: 1, outcome: outcome, reason: nil, steps: [],
      checks: [], inputs: [:], summary: [], json: nil, error: nil, warnings: [], config: .sample
    )
  }
}

extension CatalogEntry {
  /// An entry with only the fields a test cares about.
  static func sample(
    shape: String = "single",
    requires: [String] = [],
    inputs: String = "[]",
    highlights: [String] = [],
    checks: String = "[]",
    timeoutSeconds: Double = 5,
    ios: String = "available"
  ) throws -> CatalogEntry {
    let json = """
    {
      "id": "test.case", "group": "wallet", "title": "Test", "summary": "A test", "shape": "\(shape)", "risk": "read",
      "requires": \(requires), "inputs": \(inputs), "highlights": \(highlights), "checks": \(checks), "suites": [],
      "platforms": { "ios": "\(ios)" }, "sdkCalls": [], "source": "File.swift", "timeoutSeconds": \(timeoutSeconds)
    }
    """
    return try JSONDecoder().decode(CatalogEntry.self, from: Data(json.utf8))
  }
}
