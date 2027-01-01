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
