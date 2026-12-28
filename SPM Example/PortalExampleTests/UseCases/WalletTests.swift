//
//  WalletTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

@MainActor
final class WalletTests: XCTestCase {
  func testCreateReturnsBothAddresses() async throws {
    let record = try await run(CreateWallet(wallet: FakeWalletCalls()), in: AppState(account: .demoUser))
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(record.summary.map(\.label), ["Ethereum", "Solana"])
  }

  func testAWrongAddressFails() async throws {
    let record = try await run(CreateWallet(wallet: FakeWalletCalls(ethereum: "0x1")), in: AppState(account: .demoUser))
    XCTAssertEqual(record.outcome, .failed)
  }

  func testDeleteFailsIfTheWalletIsStillThere() async throws {
    let deleted = try await run(DeleteKeychain(wallet: FakeWalletCalls(isOnDevice: false)))
    XCTAssertEqual(deleted.outcome, .passed, deleted.reason?.hidden ?? "")
    let kept = try await run(DeleteKeychain(wallet: FakeWalletCalls(isOnDevice: true)))
    XCTAssertEqual(kept.outcome, .failed)
  }
}

private struct FakeWalletCalls: WalletCalls {
  var ethereum = "0x9c2f6a1b3e5d7c8f0a2b4c6d8e0f1a3b5c7d41be"
  var isOnDevice = true

  func createWallet() async throws -> CreatedWallet {
    CreatedWallet(ethereum: ethereum, solana: "7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU")
  }

  func createSolanaWallet() async throws -> String { "7xKXtg2CW87d97TXJSDpbD5jBkheTqA83TZRuJosgAsU" }

  func walletReport() async throws -> WalletReport {
    WalletReport(walletExists: true, onDevice: isOnDevice, backedUp: false, recoverable: false, recoveryMethods: [], addresses: [:])
  }

  func deleteFromDevice() async throws {}
}
