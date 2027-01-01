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
  func address(ofPublicKey _: String) async throws -> String { signer }
}

/// The order in which a use case called its fakes.
final class Calls: @unchecked Sendable {
  var names: [String] = []
}

struct FakeBackups: BackupCalls {
  static let address = "0x9c2f6a1b3e5d7c8f0a2b4c6d8e0f1a3b5c7d41be"

  let calls: Calls
  var solana = "7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU"
  var isActive = true
  var recovered = address

  func backUp(with _: BackupMethods, password: String?) async throws -> PortalBackupWalletResult {
    calls.names.append(password == nil ? "back up without a password" : "back up")
    return PortalBackupWalletResult(cipherText: "cipher", backupSharePairIds: ["pair"], storageCallback: {})
  }

  func complete(_: PortalBackupWalletResult) async throws -> Bool {
    calls.names.append("complete")
    return isActive
  }

  func addSolanaAndBackUp(with method: BackupMethods, password _: String?) async throws -> (solana: String, backup: PortalBackupWalletResult) {
    calls.names.append("add Solana with \(method.title)")
    let backup = PortalBackupWalletResult(cipherText: "cipher", backupSharePairIds: ["pair"], storageCallback: {})
    return (solana, backup)
  }

  func recover(with _: BackupMethods, password _: String?, cipherText: String?) async throws -> RecoveredWallet {
    calls.names.append("recover with \(cipherText ?? "nothing")")
    return RecoveredWallet(ethereum: recovered, solana: solana, onDevice: true)
  }

  func client() async throws -> ClientResponse { try .sample(ethereum: Self.address, solana: solana) }
}

struct FakeCipherTexts: CipherTextStoring {
  let calls: Calls
  /// `nil` when there is nowhere to keep it.
  var place: BackupShareStorage? = .custodian(exchangeUserId: "42")

  func place(for _: ClientResponse) async throws -> BackupShareStorage {
    guard let place else { throw NoBackupShareStorageError() }
    return place
  }

  func store(_: PortalBackupWalletResult, of _: BackupMethods) async throws { calls.names.append("store") }

  func cipherText(of _: BackupMethods, for _: ClientResponse) async throws -> String? {
    calls.names.append("read")
    return "cipher"
  }
}

/// What a fake throws for the calls its test doesn't need.
struct NotFaked: Error {}

extension AssetCalls {
  func assets(on _: String) async throws -> NetworkAssets { throw NotFaked() }
  func allAssets(on _: String) async throws -> AssetsResponse { throw NotFaked() }
  func balances(on _: String) async throws -> [FetchedBalance] { throw NotFaked() }
  func nfts(on _: String) async throws -> [NftAsset] { throw NotFaked() }
  func address(on _: String) async throws -> String { throw NotFaked() }
  func send(_: String, of _: String, to _: String, chainID _: String) async throws -> SentAsset { throw NotFaked() }
  func receiveTestnet(_: String, of _: String, chainID _: String) async throws -> FundResponse { throw NotFaked() }
}

extension TransactionCalls {
  func buildEVM(_: String, of _: String, to _: String, chainID _: String) async throws -> BuildEip115TransactionResponse { throw NotFaked() }
  func buildSolana(_: String, of _: String, to _: String, chainID _: String) async throws -> BuildSolanaTransactionResponse { throw NotFaked() }
  func send(_: Eip115Transaction, chainID _: String) async throws -> String { throw NotFaked() }
  func send(_: Eip115Transaction, chainID _: String, idempotencyKey _: String) async throws -> String { throw NotFaked() }
  func simulate(value _: String, to _: String, chainID _: String) async throws -> SimulatedTransaction { throw NotFaked() }
  func evaluate(value _: String, to _: String, operation _: String, chainID _: String) async throws -> BlockaidValidateTrxRes { throw NotFaked() }
  func history(on _: String, limit _: Int) async throws -> [FetchedTransaction] { throw NotFaked() }
  func details(of _: String, on _: String) async throws -> TransactionLookupResponse { throw NotFaked() }
  func solanaTransaction(_: String, chainID _: String) async throws -> NodeAnswer { throw NotFaked() }
  func outcome(of _: String, chainID _: String) async throws -> TransactionOutcome { throw NotFaked() }
}

extension WalletCalls {
  func signingShares() async throws -> [FetchedSharePair] { throw NotFaked() }
  func backupShares() async throws -> [FetchedSharePair] { throw NotFaked() }
  func capabilities() async throws -> WalletCapabilitiesResponse { throw NotFaked() }
}

struct FakeWalletCalls: WalletCalls {
  var ethereum = "0x9c2f6a1b3e5d7c8f0a2b4c6d8e0f1a3b5c7d41be"
  var isOnDevice = true
  var calls = Calls()

  func createWallet() async throws -> CreatedWallet {
    calls.names.append("create")
    return CreatedWallet(ethereum: ethereum, solana: "7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU")
  }

  func createSolanaWallet() async throws -> String { "7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU" }

  func walletReport() async throws -> WalletReport {
    WalletReport(walletExists: true, onDevice: isOnDevice, backedUp: false, recoverable: false, recoveryMethods: [], addresses: [:])
  }

  func deleteFromDevice() async throws {}
}

/// Answers for every network in `assets`, and fails for the others.
struct FakeAssets: AssetCalls {
  var assets: [String: NetworkAssets] = [:]

  func assets(on chainID: String) async throws -> NetworkAssets {
    guard let answer = assets[chainID] else { throw URLError(.timedOut) }
    return answer
  }
}

/// Sends whatever it is asked to, and says how that ended on the network.
final class FakeTransfers: AssetCalls, TransactionCalls, @unchecked Sendable {
  private(set) var requests: [String] = []
  var outcome = TransactionOutcome.success
  /// The networks whose faucet has nothing left.
  var emptyFaucets: Set<String> = []
  /// The tokens of the wallet by network, by symbol. The native coin is called `native`.
  var held: [String: [String: String]] = [:]
  /// Looking up a transaction fails.
  var isDown = false

  func send(_ amount: String, of token: String, to recipient: String, chainID: String) async throws -> SentAsset {
    requests.append("send \(amount) \(token) to \(recipient) on \(chainID)")
    return SentAsset(txHash: .sampleHash, idempotencyKey: "key")
  }

  func buildEVM(_ amount: String, of token: String, to recipient: String, chainID: String) async throws -> BuildEip115TransactionResponse {
    requests.append("build \(amount) \(token) to \(recipient) on \(chainID)")
    let json = """
    {
      "transaction": { "from": "0x1", "to": "\(recipient)", "value": "0x2" },
      "metadata": {
        "amount": "\(amount)", "fromAddress": "0x1", "toAddress": "\(recipient)", "tokenDecimals": 18, "tokenSymbol": "\(token)", "rawAmount": "2"
      }
    }
    """
    return try JSONDecoder().decode(BuildEip115TransactionResponse.self, from: Data(json.utf8))
  }

  func send(_ transaction: Eip115Transaction, chainID: String) async throws -> String {
    requests.append("send \(transaction.value ?? "") to \(transaction.to) on \(chainID)")
    return .sampleHash
  }

  func receiveTestnet(_ amount: String, of token: String, chainID: String) async throws -> FundResponse {
    guard !emptyFaucets.contains(chainID) else { throw FaucetError.refused("Daily limit reached") }
    requests.append("receive \(amount) \(token) on \(chainID)")
    let json = """
    {
      "data": { "explorerUrl": "https://example.com", "txHash": "\(String.sampleHash)" },
      "metadata": {
        "amount": "\(amount)", "chainId": "\(chainID)", "clientId": "c", "custodianId": "1", "environmentId": "1", "token": "\(token)"
      }
    }
    """
    return try JSONDecoder().decode(FundResponse.self, from: Data(json.utf8))
  }

  func outcome(of _: String, chainID _: String) async throws -> TransactionOutcome { outcome }

  func address(on chainID: String) async throws -> String { chainID.hasPrefix("solana:") ? "wallet-solana" : "0xwallet" }

  func allAssets(on chainID: String) async throws -> AssetsResponse {
    let tokens = held[chainID] ?? [:]
    let others = tokens.filter { $0.key != "native" }.map { ["symbol": $0.key, "balance": $0.value] }
    let answer: [String: Any] = ["nativeBalance": ["balance": tokens["native"] ?? "0"], "tokenBalances": others]
    return try JSONDecoder().decode(AssetsResponse.self, from: JSONSerialization.data(withJSONObject: answer))
  }

  /// The faucet sent everything.
  /// The faucet sent everything.
  func details(of hash: String, on chain: String) async throws -> TransactionLookupResponse {
    if isDown { throw NotFaked() }
    let solana = #"{ "signature": "s", "status": "confirmed", "transactionDetails": { "transaction": { "message": { "accountKeys": ["faucet-solana", "x"] } } } }"#
    let evm = #"{ "hash": "\#(hash)", "from": "0xfaucet", "value": "0x1", "nonce": "0x1", "gas": "0x1", "input": "0x", "type": "0x2", "status": "0x1" }"#
    let json = chain.hasPrefix("solana:") ? #"{ "solanaTransaction": \#(solana) }"# : #"{ "evmTransaction": \#(evm) }"#
    return try JSONDecoder().decode(TransactionLookupResponse.self, from: Data(json.utf8))
  }
}

extension String {
  static let sampleHash = "0x" + String(repeating: "ab", count: 32)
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

  var isPortalManaged = false
  var problem: Error?
  private(set) var clearedSessions = 0

  func client() async throws -> ClientResponse {
    if let problem { throw problem }
    return try .sample(ethereum: "0x1", solana: "", isPortalManaged: isPortalManaged)
  }

  func clearSession() async throws { clearedSessions += 1 }
}

struct FakeBackend: DemoBackend {
  var result: Swift.Result<UserResult, Error> = .success(.sample)

  func signUp(username _: String, isAccountAbstracted _: Bool) async throws -> UserResult { try result.get() }
  func signIn(username _: String) async throws -> UserResult { try result.get() }
  func register(_ client: ClientRegistrationRequest, session: String) async throws -> String {
    try "\(result.get().exchangeUserId) for \(client.username) with \(session)"
  }
}

extension SessionStore {
  /// A session with fakes around it, and settings of its own.
  static func fake(_ backend: FakeBackend = FakeBackend(), connection: FakeConnection? = nil) throws -> SessionStore {
    try SessionStore(
      settings: .fake(), connection: connection ?? FakeConnection(), storage: FakeStorage(), portalAuth: FakeClientAuth(),
      masker: Masker(), log: FakeLog(),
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
  func record(_ id: UUID) -> RunRecord? { history.first { $0.id == id } }
  var history: [RunRecord] { record.map { [$0] } ?? [] }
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
  static func sample(ethereum: String, solana: String, isPortalManaged: Bool = false) throws -> ClientResponse {
    try JSONDecoder().decode(ClientResponse.self, from: Data("""
    {
      "id": "client", "custodian": { "id": "1", "name": "Demo" }, "createdAt": "",
      "environment": { "id": "1", "name": "Demo", "backupWithPortalEnabled": \(isPortalManaged) }, "isAccountAbstracted": false, "wallets": [],
      "metadata": { "namespaces": {
        "eip155": { "address": "\(ethereum)", "curve": "SECP256K1" },
        "solana": { "address": "\(solana)", "curve": "ED25519" }
      } }
    }
    """.utf8))
  }
}

extension Network {
  static let monad = Network(id: "eip155:10143", name: "Monad testnet", family: "eip155", isTestnet: true, explorer: "https://scan.example/{hash}")
  static let base = Network(id: "eip155:8453", name: "Base", family: "eip155", isTestnet: false, explorer: "https://scan.example/{hash}")
  static let solana = Network(id: "solana:1", name: "Solana", family: "solana", isTestnet: false, explorer: "https://scan.example/{hash}")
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
  static let sample = sample(user: MaskedText(parts: [.init(text: "ada-lovelace", isSensitive: true)]))

  static func sample(user: MaskedText? = nil, options: AppOptions = AppOptions()) -> ConfigSnapshot {
    ConfigSnapshot(
      options: options,
      signIn: "demoUser",
      isAccountAbstracted: false,
      user: user,
      build: BuildInfo(
        sdkVersion: "1", sdkCommit: "c", sdkBranch: "b", sdkHasUncommittedChanges: false,
        sdkSource: "local", buildType: "debug", appBuild: "1"
      ),
      device: DeviceInfo(id: "udid", name: "iPhone", model: "iPhone", osVersion: "26")
    )
  }
}

extension RunRecord {
  static func sample(_ outcome: RunOutcome, json: String) -> RunRecord {
    sample(outcome, json: MaskedText(parts: [.init(text: json, isSensitive: false)]))
  }

  static func sample(_ outcome: RunOutcome, json: MaskedText? = nil) -> RunRecord {
    RunRecord(
      id: UUID(), useCaseID: "test.case", startedAt: Date(), duration: 1, outcome: outcome, reason: nil, steps: [],
      checks: [], inputs: [:], summary: [], json: json, error: nil, warnings: [], config: .sample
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
    ios: String = "available",
    screen: String = "generic"
  ) throws -> CatalogEntry {
    let json = """
    {
      "id": "test.case", "group": "wallet", "title": "Test", "summary": "A test", "shape": "\(shape)", "risk": "\(risk)",
      "requires": \(requires), "inputs": \(inputs), "highlights": \(highlights), "checks": \(checks), "suites": [],
      "platforms": { "ios": "\(ios)" }, "sdkCalls": [], "source": "File.swift", "timeoutSeconds": \(timeoutSeconds),
      "partner": \(partner.map { "\"\($0)\"" } ?? "null"), "screen": "\(screen)"
    }
    """
    return try JSONDecoder().decode(CatalogEntry.self, from: Data(json.utf8))
  }
}
