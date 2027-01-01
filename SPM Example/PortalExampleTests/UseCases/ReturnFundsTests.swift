//
//  ReturnFundsTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class ReturnFundsTests: XCTestCase {
  private let monad = "eip155:10143", solana = "solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1"
  private let transfers = FakeTransfers()
  private lazy var gas = FixedGas(transfers)
  private let store = UserDefaults(suiteName: "ReturnFundsTests")!
  private lazy var memory = FaucetMemory(store: store)

  override func tearDown() {
    store.removePersistentDomain(forName: "ReturnFundsTests")
  }

  private func give(_ amount: String, _ token: String, on network: String, to wallet: String? = nil) async throws {
    let own = try await transfers.address(on: network)
    memory.keep(.init(wallet: wallet ?? own, network: network, token: token, amount: amount, txHash: "0x\(token)"))
  }

  private func giveBack() async throws -> RunRecord {
    try await run(ReturnFunds(assets: transfers, transactions: transfers, gas: gas, memory: memory, testNetworks: [monad, solana]))
  }

  /// The native coin pays for the transfers of the others.
  func testTheNativeCoinGoesLastAndKeepsItsFee() async throws {
    try await give("0.3", "MON", on: monad)
    try await give("0.1", "USDC", on: monad)
    transfers.held = [monad: ["USDC": "0.09"]]
    gas.held = "0.25"
    let record = try await giveBack()
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(transfers.requests, ["send 0.09 USDC to 0xfaucet on \(monad)", "send 0.244 NATIVE to 0xfaucet on \(monad)"])
    XCTAssertEqual(memory.gifts, [])
  }

  func testASmartAccountGivesBackEverythingBecausePortalPaysItsGas() async throws {
    try await give("0.3", "MON", on: monad)
    try await give("0.1", "USDC", on: monad)
    transfers.held = [monad: ["USDC": "0.1"]]
    gas.held = "0.299"
    gas.fee = 0
    let record = try await giveBack()
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(transfers.requests, ["send 0.1 USDC to 0xfaucet on \(monad)", "send 0.299 NATIVE to 0xfaucet on \(monad)"])
  }

  /// A person can have put their own test money in the same wallet.
  func testNeverSendsMoreThanTheFaucetGave() async throws {
    try await give("0.3", "MON", on: monad)
    gas.held = "5"
    _ = try await giveBack()
    XCTAssertEqual(transfers.requests, ["send 0.3 NATIVE to 0xfaucet on \(monad)"])
  }

  func testSolanaKeepsEnoughForItsFeeAndTheAccount() async throws {
    try await give("0.01", "SOL", on: solana)
    transfers.held = [solana: ["native": "0.0099"]]
    _ = try await giveBack()
    XCTAssertEqual(transfers.requests, ["send 0.0089 NATIVE to faucet-solana on \(solana)"])
  }

  func testTheMoneyOfAnotherWalletOrARealNetworkStaysWhereItIs() async throws {
    try await give("0.3", "MON", on: monad, to: "0xother")
    try await give("0.3", "MON", on: "eip155:143")
    gas.held = "5"
    let record = try await giveBack()
    XCTAssertEqual(record.outcome, .notRun)
    XCTAssertEqual(transfers.requests, [])
    XCTAssertEqual(memory.gifts.count, 2)
  }

  func testWhatCostsMoreToSendThanItIsStays() async throws {
    try await give("0.01", "NATIVE", on: monad)
    gas.held = "0.005"
    let record = try await giveBack()
    XCTAssertEqual(record.outcome, .notRun)
    XCTAssertEqual(transfers.requests, [])
  }

  /// The next try can still return it, also after the app was closed.
  func testATransferThatFailsIsNotForgotten() async throws {
    try await give("0.3", "MON", on: monad)
    gas.held = "0.3"
    transfers.outcome = .failed
    let record = try await giveBack()
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(FaucetMemory(store: store).gifts.map(\.token), ["MON"])
  }

  /// The faucet answers before its transfer is done, so the money can still arrive after a time-out.
  func testEveryGiftIsRememberedAtOnce() async throws {
    transfers.outcome = .failed
    let assets = #"[{ "network": "eip155:10143", "token": "MON", "amount": "0.3" }]"#
    _ = try await run(FundWallet(id: "send.fundWallet", assets: transfers, transactions: transfers, memory: memory), inputs: ["assets": assets])
    _ = try await run(ReceiveTestnet(assets: transfers, memory: memory))
    XCTAssertEqual(memory.gifts.map(\.amount), ["0.3", "0.01"])
    XCTAssertEqual(memory.gifts.map(\.wallet), ["0xwallet", "0xwallet"])
  }
}

/// The balance of a wallet whose every transfer costs 0.003. A node shows the old one once more after it.
private final class FixedGas: GasCalls {
  let transfers: FakeTransfers
  var held = "0", fee = Decimal(string: "0.003")!
  private let unit = pow(Decimal(10), 18)
  private var seen = 0

  init(_ transfers: FakeTransfers) { self.transfers = transfers }

  func sendAsset(_: Transfer, sponsorGas _: Bool?) async throws -> String { throw NotFaked() }
  func sendTransaction(_: Transfer, sponsorGas _: Bool?) async throws -> String { throw NotFaked() }

  func balance(on _: String) async throws -> Decimal {
    defer { seen = transfers.requests.count }
    return ((Decimal(string: held) ?? 0) - fee * Decimal(seen)) * unit
  }

  func transferFee(on _: String) async throws -> Decimal { fee * unit }
}
