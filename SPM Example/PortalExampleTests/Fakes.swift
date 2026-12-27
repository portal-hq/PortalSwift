//
//  Fakes.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

import Foundation
@testable import PortalExample
import PortalSwift
import XCTest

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
  var signedTransaction = String(repeating: "ab", count: 110)

  func personalSign(_: String, chainID _: String) async throws -> String { signature }
  func ethSign(_: String, chainID _: String) async throws -> String { signature }
  func signTypedData(_: TypedMessage, chainID _: String) async throws -> String { signature }
  func rawSign(_: String, chainID _: String) async throws -> String { String(signature.dropFirst(2)) }
  func signTransaction(to _: String, value _: String, chainID _: String) async throws -> String { signedTransaction }
  func signUserOperation(callData: String, chainID _: String) async throws -> SignedUserOperation {
    SignedUserOperation(sender: signer, nonce: "0x0", callData: callData, signature: "0x00000000" + signature.dropFirst(2))
  }

  func signer(of _: String, over _: SignedContent) async throws -> String { signer }
  func signingAddress(chainID _: String) async throws -> String { expectedSigner }
}

/// Answers for every network in `assets`, and fails for the others.
struct FakeAssets: AssetCalls {
  var assets: [String: NetworkAssets] = [:]

  func assets(on chainID: String) async throws -> NetworkAssets {
    guard let answer = assets[chainID] else { throw URLError(.timedOut) }
    return answer
  }

  func receiveTestnet(_: String, of _: String, chainID _: String) async throws -> FundResponse { throw URLError(.timedOut) }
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

extension SessionStore {
  /// A session with fakes around it, and settings of its own.
  static func fake(_ backend: FakeBackend = FakeBackend(), connection: FakeConnection? = nil) throws -> SessionStore {
    try SessionStore(
      settings: .fake(), connection: connection ?? FakeConnection(), storage: FakeStorage(), masker: Masker(),
      config: { AppConfig(environment: $0, backupMode: $1, buildValues: [:]) },
      backend: { _ in backend }
    )
  }
}

extension AppSettings {
  static func fake() throws -> AppSettings {
    let store = try XCTUnwrap(UserDefaults(suiteName: "Fakes"))
    store.removePersistentDomain(forName: "Fakes")
    return AppSettings(store: store, launch: LaunchOptions(values: [:]), firstLaunch: AppOptions())
  }
}

@MainActor
final class FakeWallet: WalletStatus {
  @Published var wallet = WalletState()
  var updates: Published<WalletState>.Publisher { $wallet }
  private(set) var refreshes = 0

  func refreshWallet() async { refreshes += 1 }
}

extension XCTestCase {
  /// Runs a use case as the app does, with its own catalog entry and default inputs.
  @MainActor
  func run(_ useCase: UseCase, inputs: [String: String] = [:], in state: AppState = .ready) async throws -> RunRecord {
    let spec = try ExampleSpec(bundle: .main)
    let entry = try XCTUnwrap(spec.catalog.entry(useCase.id))
    let runner = UseCaseRunner(
      useCases: [useCase], journal: .temporary, masker: Masker(), log: FakeLog(), appState: { state }, config: { .sample }
    )
    let all = try spec.defaultInputs(for: entry, environment: .staging).merging(inputs) { $1 }
    return try await runner.start(entry, inputs: all).end()
  }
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
  func record(_ id: UUID) -> RunRecord? { record?.id == id ? record : nil }
  var isBusy = false
}

extension RunJournal {
  /// One that starts empty.
  static var temporary: RunJournal {
    RunJournal(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
  }
}

extension UserResult {
  static let sample = UserResult(clientApiKey: "client-key-123456", clientId: "client", exchangeUserId: "42", username: "ada")
}

extension ClientResponse {
  /// The client of a user whose wallet has these addresses.
  static func sample(ethereum: String, solana: String) throws -> ClientResponse {
    try JSONDecoder().decode(ClientResponse.self, from: Data("""
    {
      "id": "client", "custodian": { "id": "1", "name": "Demo" }, "createdAt": "", "isAccountAbstracted": false, "wallets": [],
      "metadata": { "namespaces": {
        "eip155": { "address": "\(ethereum)", "curve": "SECP256K1" },
        "solana": { "address": "\(solana)", "curve": "ED25519" }
      } }
    }
    """.utf8))
  }
}

extension Network {
  static let monad = Network(id: "eip155:10143", name: "Monad testnet", family: "eip155", isTestnet: true)
  static let base = Network(id: "eip155:8453", name: "Base", family: "eip155", isTestnet: false)
  static let solana = Network(id: "solana:1", name: "Solana", family: "solana", isTestnet: false)
}

extension WalletState {
  static let ready = WalletState(isLoaded: true, addresses: [.init(id: "eip155", name: "EVM", value: "0x1")], isOnDevice: true)
}

extension AppState {
  static let ready = AppState(account: .demoUser, hasWallet: true, isWalletOnDevice: true)
  /// Signed in on a new device, with a password backup.
  static let backedUp = AppState(account: .demoUser, hasWallet: true, backupMethods: ["Password"])
}

extension ConfigSnapshot {
  static let sample = ConfigSnapshot(
    options: AppOptions(),
    signIn: "demoUser",
    isAccountAbstracted: false,
    user: MaskedText(parts: [.init(text: "ada-lovelace", isSensitive: true)]),
    build: BuildInfo(
      sdkVersion: "1", sdkCommit: "c", sdkBranch: "b", sdkHasUncommittedChanges: false,
      sdkSource: "local", buildType: "debug", appBuild: "1"
    ),
    device: DeviceInfo(id: "udid", name: "iPhone", model: "iPhone", osVersion: "26")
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
    risk: String = "read",
    requires: [String] = [],
    inputs: String = "[]",
    highlights: [String] = [],
    checks: String = "[]",
    timeoutSeconds: Double = 5,
    partner: String? = nil,
    ios: String = "available"
  ) throws -> CatalogEntry {
    let json = """
    {
      "id": "test.case", "group": "wallet", "title": "Test", "summary": "A test", "shape": "\(shape)", "risk": "\(risk)",
      "requires": \(requires), "inputs": \(inputs), "highlights": \(highlights), "checks": \(checks), "suites": [],
      "platforms": { "ios": "\(ios)" }, "sdkCalls": [], "source": "File.swift", "timeoutSeconds": \(timeoutSeconds),
      "partner": \(partner.map { "\"\($0)\"" } ?? "null")
    }
    """
    return try JSONDecoder().decode(CatalogEntry.self, from: Data(json.utf8))
  }
}
