//
//  SmartAccountTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

/// The account type, who pays the gas, and delegations.
@MainActor
final class SmartAccountTests: XCTestCase {
  private let transfers = FakeTransfers()

  // MARK: - Upgrade to EIP-7702

  func testAnUpgradePassesOnlyWhenTheAccountTypeChanged() async throws {
    let upgraded = try await run(UpgradeTo7702(accounts: FakeAccounts(), transactions: transfers), in: .smart)
    XCTAssertEqual(upgraded.outcome, .passed, upgraded.reason?.hidden ?? "")
    XCTAssertEqual(upgraded.steps.map(\.name), ["Sign the upgrade", "Wait for the network", "Read the account type"])

    let unchanged = try await run(UpgradeTo7702(accounts: FakeAccounts(status: "EIP_155_EOA"), transactions: transfers), in: .smart)
    XCTAssertEqual(unchanged.outcome, .failed)
  }

  // MARK: - Gas

  func testTheBalanceSaysWhoPaidTheGas() async throws {
    let gas = FakeGas()
    let record = try await run(SponsorMatrix(gas: gas, transactions: transfers), in: .smart)
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(gas.asked, ["asset nil", "asset true", "asset false", "request nil", "request true", "request false"])
  }

  /// The old apps reported this one as passed whatever happened.
  func testAPromiseToPayThatIsNotKeptFails() async throws {
    let gas = FakeGas()
    gas.portalPays = false
    let record = try await run(SponsorMatrix(gas: gas, transactions: transfers), in: .smart)
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.checks.filter { !$0.passed }.count, 4)
  }

  func testOneTransferThatFailsStillLeavesTheOtherFive() async throws {
    let gas = FakeGas()
    gas.refusesSponsoring = true
    let record = try await run(SponsorMatrix(gas: gas, transactions: transfers), in: .smart)
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.steps.map(\.outcome), [.passed, .failed, .passed, .passed, .failed, .passed])
  }

  // MARK: - Delegations

  func testAnApprovalIsSentAndReadBack() async throws {
    let delegations = FakeDelegations()
    let record = try await run(delegation("delegations.approve.evm", delegations), inputs: ["delegate": "0xAB"])
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(record.steps.map(\.name), ["Build the approval", "Sign and send", "Wait for the network", "Read the delegation"])
    XCTAssertEqual(delegations.asked, ["approve 0xAB for 0.02 USDC", "send 0x2"])
  }

  func testAnApprovalThatChangedNothingFails() async throws {
    let delegations = FakeDelegations()
    delegations.ignoresChanges = true
    let record = try await run(delegation("delegations.approveAndSubmit", delegations))
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.checks.filter { !$0.passed }.map(\.name), ["Is delegated is true"])
  }

  func testARevokedDelegateCanSpendNothing() async throws {
    let delegations = FakeDelegations()
    _ = try await delegations.approve("0xAB", toSpend: "1", of: "USDC", chainID: "eip155:10143")
    for id in ["delegations.revoke.evm", "delegations.revokeAndSubmit"] {
      let record = try await run(delegation(id, delegations), inputs: ["delegate": "0xab"])
      XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    }
  }

  func testATransferNeedsAnOwner() async throws {
    let without = try await run(delegation("delegations.transferFrom.evm", FakeDelegations()))
    XCTAssertEqual(without.reason?.hidden, "Enter a value for owner")

    let delegations = FakeDelegations()
    for id in ["delegations.transferFrom.evm", "delegations.transferAndSubmit"] {
      let record = try await run(delegation(id, delegations), inputs: ["owner": "0x7", "to": "0x8"])
      XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    }
    XCTAssertEqual(delegations.asked, ["transfer 0.01 USDC from 0x7 to 0x8", "send 0x2", "transfer 0.01 USDC from 0x7 to 0x8"])
  }

  func testATransactionThatTheNetworkRejectsFails() async throws {
    transfers.outcome = .failed
    let record = try await run(delegation("delegations.transferAndSubmit", FakeDelegations()), inputs: ["owner": "0x7"])
    XCTAssertEqual(record.outcome, .failed)
  }

  private func delegation(_ id: String, _ delegations: FakeDelegations) throws -> UseCase {
    try XCTUnwrap(delegationUseCases(delegations, transfers).first { $0.id == id })
  }
}

private extension AppState {
  static var smart: AppState {
    var state = AppState.ready
    state.isAccountAbstracted = true
    return state
  }
}

private struct FakeAccounts: AccountTypeCalls {
  var status = "EIP_7702_EOA"
  private let address = "0x9c2f6a1b3e5d7c8f0a2b4c6d8e0f1a3b5c7d41be"

  func status(on chainID: String) async throws -> EvmAccountTypeResponse {
    EvmAccountTypeResponse(data: .init(status: status), metadata: .init(chainId: chainID, eoaAddress: address))
  }

  func addresses(on _: String) async throws -> EvmAccountTypeAddresses { EvmAccountTypeAddresses(eoaAddress: address) }
  func upgradeTo7702(on _: String) async throws -> String { .sampleHash }
  func refreshAddresses() async {}
}

/// A wallet with one coin. Each transfer costs 0.001 in gas, for Portal or for the wallet.
private final class FakeGas: GasCalls {
  private(set) var asked: [String] = []
  var portalPays = true
  var refusesSponsoring = false
  private var balance = Decimal(sign: .plus, exponent: 18, significand: 1)

  func sendAsset(_ transfer: Transfer, sponsorGas: Bool?) async throws -> String { try send(transfer, sponsorGas, "asset") }
  func sendTransaction(_ transfer: Transfer, sponsorGas: Bool?) async throws -> String { try send(transfer, sponsorGas, "request") }
  func balance(on _: String) async throws -> Decimal { balance }
  func transferFee(on _: String) async throws -> Decimal { 0 }

  private func send(_ transfer: Transfer, _ sponsorGas: Bool?, _ way: String) throws -> String {
    asked.append("\(way) \(sponsorGas.map(String.init) ?? "nil")")
    if refusesSponsoring, sponsorGas == true { throw TransactionError.notBuilt("Gas sponsorship was declined") }
    let gas = sponsorGas != false && portalPays ? 0 : Decimal(sign: .plus, exponent: -3, significand: 1)
    balance -= ((Decimal(string: transfer.amount) ?? 0) + gas) * Decimal(sign: .plus, exponent: 18, significand: 1)
    return .sampleHash
  }
}

private final class FakeDelegations: DelegationCalls {
  private(set) var asked: [String] = []
  var ignoresChanges = false
  private var allowed: [String: String] = [:]
  private let built = [DelegationTransaction.evm(ConstructedEipTransaction(from: "0x1", to: "0x2"))]

  func status(of delegate: String, token: String, chainID: String) async throws -> DelegationStatusResponse {
    let amount = allowed[delegate.lowercased()]
    return DelegationStatusResponse(
      chainId: chainID, token: token, tokenAddress: "0x2", balance: "0.1",
      delegations: amount.map { [DelegationStatus(address: delegate.lowercased(), delegateAmount: $0, delegateAmountRaw: $0)] } ?? []
    )
  }

  func approve(_ delegate: String, toSpend amount: String, of token: String, chainID _: String) async throws -> [DelegationTransaction] {
    asked.append("approve \(delegate) for \(amount) \(token)")
    if !ignoresChanges { allowed[delegate.lowercased()] = amount }
    return built
  }

  func revoke(_ delegate: String, token: String, chainID _: String) async throws -> [DelegationTransaction] {
    asked.append("revoke \(delegate) for \(token)")
    if !ignoresChanges { allowed[delegate.lowercased()] = nil }
    return built
  }

  func transfer(_ amount: String, of token: String, from owner: String, to recipient: String, chainID _: String) async throws -> [DelegationTransaction] {
    asked.append("transfer \(amount) \(token) from \(owner) to \(recipient)")
    return built
  }

  func send(_ transaction: DelegationTransaction, chainID _: String) async throws -> String {
    asked.append("send \(transaction.evmTransaction?.to ?? "")")
    return .sampleHash
  }

  private let submitted = SentTransactions(hashes: [.sampleHash], progress: ["signing 1 of 1", "submitted 1 of 1"])

  func approveAndSubmit(_ delegate: String, toSpend amount: String, of token: String, chainID: String) async throws -> SentTransactions {
    _ = try await approve(delegate, toSpend: amount, of: token, chainID: chainID)
    return submitted
  }

  func revokeAndSubmit(_ delegate: String, token: String, chainID: String) async throws -> SentTransactions {
    _ = try await revoke(delegate, token: token, chainID: chainID)
    return submitted
  }

  func transferAndSubmit(
    _ amount: String, of token: String, from owner: String, to recipient: String, chainID: String
  ) async throws -> SentTransactions {
    _ = try await transfer(amount, of: token, from: owner, to: recipient, chainID: chainID)
    return submitted
  }
}
