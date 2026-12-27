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

  func testTheFaucetGetsTheInputs() async throws {
    let assets = FaucetFake()
    let record = try await run(ReceiveTestnet(assets: assets), inputs: ["amount": "0.02"])
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(assets.request, ["0.02", "NATIVE", "eip155:10143"])
  }

  func testAFaucetThatSendsNothingFails() async throws {
    let record = try await run(ReceiveTestnet(assets: FaucetFake(error: FaucetError.refused("Daily limit reached"))))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.reason?.hidden, "The faucet sent nothing: Daily limit reached")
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
    WalletReport(walletExists: true, onDevice: isOnDevice, backedUp: false, recoverable: false, recoveryMethods: [])
  }

  func deleteFromDevice() async throws {}
}

private final class FaucetFake: AssetCalls, @unchecked Sendable {
  private(set) var request: [String] = []
  private let error: Error?

  init(error: Error? = nil) {
    self.error = error
  }

  func assets(on _: String) async throws -> NetworkAssets { throw URLError(.timedOut) }

  func receiveTestnet(_ amount: String, of token: String, chainID: String) async throws -> FundResponse {
    if let error { throw error }
    request = [amount, token, chainID]
    let json = """
    {
      "data": { "explorerUrl": "https://example.com", "txHash": "0x\(String(repeating: "ab", count: 32))" },
      "metadata": {
        "amount": "\(amount)", "chainId": "\(chainID)", "clientId": "c", "custodianId": "1", "environmentId": "1", "token": "\(token)"
      }
    }
    """
    return try JSONDecoder().decode(FundResponse.self, from: Data(json.utf8))
  }
}
