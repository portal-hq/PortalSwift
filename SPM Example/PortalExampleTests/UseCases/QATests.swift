//
//  QATests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
@testable import PortalSwift
import XCTest

@MainActor
final class QATests: XCTestCase {
  // MARK: - Failures

  private func failing(_ id: String, _ portals: FakeSeparatePortals) throws -> UseCase {
    try XCTUnwrap(FailingCall.all(portals, FakeBackups(calls: Calls())).first { $0.id == id })
  }

  func testAMadeUpKeyHasToBeRefused() async throws {
    let refused = try await run(failing("qa.failures.badApiKey", .init(error: PortalRequestsError.unauthorized)))
    XCTAssertEqual(refused.outcome, .passed)
    let accepted = try await run(failing("qa.failures.badApiKey", .init(error: nil)))
    XCTAssertEqual(accepted.reason?.hidden, DidNotFail().errorDescription)
  }

  /// A wrong error is shown as it is, so nobody has to guess what happened.
  func testAnotherErrorFails() async throws {
    let error = PortalRequestsError.internalServerError("500", url: "https://example.com")
    let record = try await run(failing("qa.failures.badApiKey", .init(error: error)))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.error?.type, "PortalRequestsError.internalServerError")
  }

  func testWithoutANetworkTheErrorIsANetworkError() async throws {
    let record = try await run(failing("qa.failures.offline", .init(error: URLError(.cannotFindHost))))
    XCTAssertEqual(record.outcome, .passed)
  }

  func testTwoBackupsAtOnce() async throws {
    let record = try await changeInProgress(FakeBackupsAtOnce(isGuarded: true))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
  }

  func testTwoBackupsThatBothFinishFail() async throws {
    let record = try await changeInProgress(FakeBackupsAtOnce(isGuarded: false))
    XCTAssertEqual(record.outcome, .failed)
  }

  private func changeInProgress(_ backups: BackupCalls) async throws -> RunRecord {
    let useCase = WalletChangeInProgress(backups: backups, cipherTexts: FakeCipherTexts(calls: Calls()))
    return try await run(useCase, inputs: ["password": "correct horse"])
  }

  // MARK: - Sending only once

  func testOnlyTheFirstSendReachesTheNetwork() async throws {
    let record = try await run(IdempotencyRejection(transactions: FakeSends(isProtected: true)))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
  }

  func testASecondSendThatWorksFails() async throws {
    let record = try await run(IdempotencyRejection(transactions: FakeSends(isProtected: false)))
    XCTAssertEqual(record.outcome, .failed)
  }

  // MARK: - Benchmarks

  func testTheTimesOfABenchmark() throws {
    let timing = try XCTUnwrap(Timing(milliseconds: [100, 900, 300, 200, 400, 500, 600, 700, 800, 1000]))
    XCTAssertEqual([timing.average, timing.median, timing.p90, timing.fastest, timing.slowest], [550, 550, 900, 100, 1000])
    XCTAssertEqual(Timing(milliseconds: [7])?.p90, 7)
    XCTAssertNil(Timing(milliseconds: []))
  }

  func testABenchmarkIsComparedWithTheLastOneOfTheSameSettings() async throws {
    let store = try XCTUnwrap(UserDefaults(suiteName: "benchmarks"))
    store.removePersistentDomain(forName: "benchmarks")
    var settings = "Enclave"
    func previous() async throws -> String? {
      let benchmark = Benchmark(id: "qa.benchmark.personalSign", history: .init(store: store), settings: { settings }) { _ in .init(work: {}) }
      let record = try await run(benchmark, inputs: ["repeats": "2"])
      XCTAssertEqual(record.outcome, .passed)
      return record.summary.first { $0.label == "Previous median ms" }?.value.hidden
    }
    let first = try await previous()
    XCTAssertEqual(first, "No earlier result")
    let second = try await previous()
    XCTAssertEqual(second, "0")
    settings = "None"
    let other = try await previous()
    XCTAssertEqual(other, "No earlier result")
  }

  func testAFailedRepeatIsCountedAndTheRestStillRuns() async throws {
    var number = 0
    let benchmark = Benchmark(id: "qa.benchmark.personalSign", history: .init(store: .standard), settings: { "test" }) { _ in
      .init(work: {
        number += 1
        if number == 2 { throw NotFaked() }
      })
    }
    let record = try await run(benchmark, inputs: ["repeats": "3"])
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.steps.map(\.outcome), [.passed, .failed, .passed])
    XCTAssertEqual(record.checks.last?.passed, false)
  }

  // MARK: - Asking before a signature

  func testNobodyIsAskedUnlessTheyWantTo() async {
    let approvals = SigningApprovals { false }
    let isApproved = await approvals.isApproved(.sample("1"))
    XCTAssertTrue(isApproved)
    XCTAssertNil(approvals.pending)
  }

  func testRequestsWaitOneAfterTheOther() async {
    let approvals = SigningApprovals { true }
    let first = Task { await approvals.isApproved(.sample("1")) }
    let second = Task { await approvals.isApproved(.sample("2")) }
    while approvals.pending == nil {
      await Task.yield()
    }
    XCTAssertEqual(approvals.pending?.id, "1")
    approvals.approve()
    while approvals.pending == nil {
      await Task.yield()
    }
    XCTAssertEqual(approvals.pending?.id, "2")
    approvals.reject()
    let answers = await [first.value, second.value]
    XCTAssertEqual(answers, [true, false])
  }

  func testApproveAsksAlthoughTheSettingIsOff() async throws {
    let approvals = SigningApprovals { false }
    let answer = Task { await approvals.answerNext(true) }
    let record = try await run(ApproveSigning(signing: FakeAskingSigning(approvals: approvals), approvals: approvals))
    await answer.value
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
  }

  func testRejectPassesOnlyWhenNothingIsSigned() async throws {
    let approvals = SigningApprovals { false }
    for (isApproved, outcome) in [(false, RunOutcome.passed), (true, .failed)] {
      let answer = Task { await approvals.answerNext(isApproved) }
      let record = try await run(RejectSigning(signing: FakeAskingSigning(approvals: approvals), approvals: approvals))
      await answer.value
      XCTAssertEqual(record.outcome, outcome)
    }
  }

  /// The SDK's call doesn't end when its task is cancelled, only when it gets an answer.
  func testStoppingTheRunRejectsTheRequest() async throws {
    let approvals = SigningApprovals { false }
    let work = Task { try await approvals.ask { await approvals.isApproved(.sample("1")) } }
    while approvals.pending == nil {
      await Task.yield()
    }
    work.cancel()
    let isApproved = try await work.value
    XCTAssertFalse(isApproved)
  }

  // MARK: - The dApp browser

  func testAVisitPassesOnlyWithTheUsersWallet() async throws {
    let wallet = "0x9c2f6a1b3e5d7c8f0a2b4c6d8e0f1a3b5c7d41be"
    for (account, outcome) in [(wallet, RunOutcome.passed), ("", .failed)] {
      let pages = FakeDappPages(visit: .init(address: "https://example.com", title: "dApp", loaded: true, account: account, expectedAccount: wallet))
      let record = try await run(BrowseDapp(browser: FakeDappBrowser(), pages: pages))
      XCTAssertEqual(record.outcome, outcome, record.reason?.hidden ?? "")
    }
  }

  func testOnlyASecureAddressOpensOrOneOnTheDevelopersComputer() async throws {
    let refused = ["http://example.com", "http://localhost.example.com", "ftp://localhost", "not an address"]
    for address in refused + ["https://example.com", "http://localhost:3000"] {
      let record = try await run(BrowseDapp(browser: FakeDappBrowser(), pages: FakeDappPages()), inputs: ["url": address])
      XCTAssertEqual(record.error?.type == "NotAWebAddress", refused.contains(address), address)
    }
  }

  func testDoneEndsTheVisitAndClosesThePage() async throws {
    let web = WebFlowViewModel(browser: FakeDappBrowser()) { _ in }
    let visit = Task { try await web.show(DappPage()) }
    while web.page == nil {
      await Task.yield()
    }
    await Task.yield()
    web.done()
    _ = try await visit.value
    XCTAssertNil(web.page)
  }
}

// MARK: - Fakes

extension SigningRequest {
  static func sample(_ id: String) -> SigningRequest {
    SigningRequest(id: id, method: "personal_sign", chainID: "eip155:10143", content: "Hello")
  }
}

extension SigningApprovals {
  /// The person at the phone.
  func answerNext(_ isApproved: Bool) async {
    while pending == nil {
      await Task.yield()
    }
    isApproved ? approve() : reject()
  }
}

extension QATools {
  @MainActor
  static func fake() -> QATools {
    QATools(
      cipherTexts: FakeCipherTexts(calls: Calls()), approvals: SigningApprovals { false }, portals: FakeSeparatePortals(),
      history: BenchmarkHistory(store: .standard), settings: { "" }, signUp: { throw NotFaked() }
    )
  }
}

struct FakeSeparatePortals: SeparatePortalCalls {
  var error: Error?

  func askWithMadeUpKey() async throws { if let error { throw error } }
  func askWithoutNetwork() async throws { if let error { throw error } }
  func wallet(for _: UserResult) async throws -> NewWallet { throw NotFaked() }
}

struct FakeDappBrowser: DappBrowserCalls {
  func open(_: URL) throws -> DappPage { DappPage() }
  func visit(to _: DappPage) async throws -> DappVisit {
    DappVisit(address: "", title: "", loaded: false, account: "", expectedAccount: "")
  }
}

struct FakeDappPages: DappPages {
  var visit = DappVisit(address: "", title: "", loaded: false, account: "", expectedAccount: "")
  func show(_: DappPage) async throws -> DappVisit { visit }
}

/// Refuses a second backup while the first one runs, as the SDK does.
private actor FakeBackupsAtOnce: BackupCalls {
  let isGuarded: Bool
  private var isRunning = false

  init(isGuarded: Bool) { self.isGuarded = isGuarded }

  func backUp(with _: BackupMethods, password _: String?) async throws -> PortalBackupWalletResult {
    if isGuarded, isRunning { throw MpcError.walletModificationAlreadyInProgress }
    isRunning = true
    try await Task.sleep(nanoseconds: 50_000_000)
    return PortalBackupWalletResult(cipherText: "cipher", backupSharePairIds: ["pair"], storageCallback: {})
  }

  func complete(_: PortalBackupWalletResult) async throws -> Bool { true }
  func client() async throws -> ClientResponse { try .sample(ethereum: FakeBackups.address, solana: "") }
  func recover(with _: BackupMethods, password _: String?, cipherText _: String?) async throws -> RecoveredWallet { throw NotFaked() }
  func addSolanaAndBackUp(with _: BackupMethods, password _: String?) async throws -> (solana: String, backup: PortalBackupWalletResult) {
    throw NotFaked()
  }
}

/// Waits for the answer before it signs, as the SDK does.
private struct FakeAskingSigning: SigningCalls {
  let approvals: SigningApprovals
  private let signing = FakeSigning()

  init(approvals: SigningApprovals) { self.approvals = approvals }

  func personalSign(_ message: String, chainID: String) async throws -> String {
    guard await approvals.isApproved(.sample("1")) else { throw ProviderSigningError.userDeclinedApproval }
    return try await signing.personalSign(message, chainID: chainID)
  }

  func ethSign(_: String, chainID _: String) async throws -> String { throw NotFaked() }
  func signTypedData(_: TypedMessage, chainID _: String) async throws -> String { throw NotFaked() }
  func rawSign(_: String, chainID _: String) async throws -> String { throw NotFaked() }
  func signTransaction(to _: String, value _: String, chainID _: String) async throws -> String { throw NotFaked() }
  func signUserOperation(callData _: String, chainID _: String) async throws -> SignedUserOperation { throw NotFaked() }
  func signer(of signature: String, over content: SignedContent) async throws -> String { try await signing.signer(of: signature, over: content) }
  func signingAddress(chainID: String) async throws -> String { try await signing.signingAddress(chainID: chainID) }
  func address(ofPublicKey _: String) async throws -> String { throw NotFaked() }
}

/// Sends a key's first transaction, and refuses the others as Portal does.
private final class FakeSends: TransactionCalls, @unchecked Sendable {
  let isProtected: Bool
  private var sent: [String: String] = [:]
  private let transfers = FakeTransfers()

  init(isProtected: Bool) { self.isProtected = isProtected }

  func buildEVM(_ amount: String, of token: String, to recipient: String, chainID: String) async throws -> BuildEip115TransactionResponse {
    let built = try await transfers.buildEVM(amount, of: token, to: recipient, chainID: chainID)
    let transaction = Eip115Transaction(from: "0x1", to: recipient, data: nil, value: amount)
    return BuildEip115TransactionResponse(transaction: transaction, metadata: built.metadata, error: nil)
  }

  func send(_ transaction: Eip115Transaction, chainID: String, idempotencyKey: String) async throws -> String {
    if isProtected, let first = sent[idempotencyKey] {
      let id = first == transaction.value ? PortalIdempotencyErrorId.requestAlreadyCompleted : PortalIdempotencyErrorId.keyReused
      throw PortalMpcError(PortalError(id: id, message: "Refused"))
    }
    sent[idempotencyKey] = transaction.value
    return try await transfers.send(transaction, chainID: chainID)
  }

  func outcome(of _: String, chainID _: String) async throws -> TransactionOutcome { .success }
}
