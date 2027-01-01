//
//  SendTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

@MainActor
final class SendTests: XCTestCase {
  private let transfers = FakeTransfers()
  private let store = UserDefaults(suiteName: "SendTests")!
  private lazy var memory = FaucetMemory(store: store)

  override func tearDown() {
    store.removePersistentDomain(forName: "SendTests")
  }

  func testTheFaucetGetsTheInputs() async throws {
    let record = try await run(ReceiveTestnet(assets: transfers, memory: memory), inputs: ["amount": "0.02"])
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(transfers.requests, ["receive 0.02 NATIVE on eip155:10143"])
  }

  func testAFaucetThatSendsNothingFails() async throws {
    transfers.emptyFaucets = ["eip155:10143"]
    let record = try await run(ReceiveTestnet(assets: transfers, memory: memory))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.reason?.hidden, "The faucet sent nothing: Daily limit reached")
  }

  func testSendAssetWaitsForTheNetwork() async throws {
    let useCase = SendAsset(id: "send.asset", assets: transfers, transactions: transfers)
    let record = try await run(useCase, inputs: ["to": "0x5", "amount": "0.5"])
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(transfers.requests, ["send 0.5 NATIVE to 0x5 on eip155:10143"])
    XCTAssertEqual(record.steps.map(\.name), ["Sign and send", "Wait for the network"])
  }

  /// A hash alone doesn't prove that anything arrived.
  func testATransactionThatTheNetworkRejectsFails() async throws {
    transfers.outcome = .failed
    let sent = try await run(SendAsset(id: "send.asset", assets: transfers, transactions: transfers))
    XCTAssertEqual(sent.outcome, .failed)
    let built = try await run(SendEVMTransaction(transactions: transfers))
    XCTAssertEqual(built.outcome, .failed)
  }

  func testTheBuiltTransactionIsTheOneThatIsSent() async throws {
    let record = try await run(SendEVMTransaction(transactions: transfers), inputs: ["to": "0x5", "amount": "1"])
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(transfers.requests, ["build 1 NATIVE to 0x5 on eip155:10143", "send 0x2 to 0x5 on eip155:10143"])
  }

  func testAnEmptyFaucetFailsButTheOthersAreStillAsked() async throws {
    transfers.emptyFaucets = ["eip155:10143"]
    let assets = """
    [{ "network": "eip155:10143", "token": "MON", "amount": "1" }, { "network": "solana:devnet", "token": "SOL", "amount": "0.01" }]
    """
    let record = try await run(FundWallet(id: "send.fundWallet", assets: transfers, transactions: transfers, memory: memory), inputs: ["assets": assets])
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.steps.map(\.outcome), [.failed, .passed])
    XCTAssertEqual(
      record.reason?.hidden, "1 of 2 steps failed. 1 MON on eip155:10143: The faucet sent nothing: Daily limit reached"
    )
    XCTAssertEqual(transfers.requests, ["receive 0.01 SOL on solana:devnet"])
  }

  /// The faucet hands out a hash before it knows if its transfer works.
  func testAFaucetTransferThatTheNetworkRejectsFails() async throws {
    transfers.outcome = .failed
    let assets = #"[{ "network": "eip155:10143", "token": "MON", "amount": "1" }]"#
    let record = try await run(FundWallet(id: "send.fundWallet", assets: transfers, transactions: transfers, memory: memory), inputs: ["assets": assets])
    XCTAssertEqual(record.outcome, .failed)
  }

  func testAnOutcomeIsKnownOnlyOnceTheNetworkHasDecided() throws {
    func outcome(_ json: String) throws -> TransactionOutcome? {
      try TransactionOutcome(JSONDecoder().decode(TransactionLookupResponse.self, from: Data(json.utf8)))
    }
    XCTAssertNil(try outcome("{}"))
    let transaction = #""hash": "0x1", "from": "0x1", "value": "0x1", "nonce": "0x1", "gas": "0x1", "input": "0x", "type": "0x2""#
    XCTAssertEqual(try outcome(#"{ "evmTransaction": { \#(transaction), "status": "0x1" } }"#), .success)
    XCTAssertEqual(try outcome(#"{ "evmTransaction": { \#(transaction), "status": "0x0" } }"#), .failed)
    XCTAssertNil(try outcome(#"{ "evmTransaction": { \#(transaction) } }"#))
  }
}
