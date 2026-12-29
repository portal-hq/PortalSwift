//
//  DelegationsAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Letting another wallet, the delegate, spend a token of this one. Portal writes the transactions,
/// and the wallet signs and sends them, in a call of its own or in the same one.
struct DelegationsAPI: DelegationCalls {
  let connection: PortalConnection

  /// How much the delegate may spend now.
  func status(of delegate: String, token: String, chainID: String) async throws -> DelegationStatusResponse {
    let portal = try await connection.portal()

    // docs:start delegation-status
    let request = GetDelegationStatusRequest(chain: chainID, token: token, delegateAddress: delegate)
    let status = try await portal.delegations.getStatus(request: request)
    // docs:end delegation-status

    return status
  }

  // MARK: - In two calls

  /// The transactions that let the delegate spend up to `amount`.
  func approve(_ delegate: String, toSpend amount: String, of token: String, chainID: String) async throws -> [DelegationTransaction] {
    let portal = try await connection.portal()

    // docs:start delegation-approve
    let request = ApproveDelegationRequest(chain: chainID, token: token, delegateAddress: delegate, amount: amount)
    let response = try await portal.delegations.approve(request: request)
    // docs:end delegation-approve

    return transactions(evm: response.transactions, solana: response.encodedTransactions)
  }

  /// The transactions that end what `approve` started.
  func revoke(_ delegate: String, token: String, chainID: String) async throws -> [DelegationTransaction] {
    let portal = try await connection.portal()

    // docs:start delegation-revoke
    let request = RevokeDelegationRequest(chain: chainID, token: token, delegateAddress: delegate)
    let response = try await portal.delegations.revoke(request: request)
    // docs:end delegation-revoke

    return transactions(evm: response.transactions, solana: response.encodedTransactions)
  }

  /// The transactions with which the delegate, who is signed in here, spends the owner's token.
  func transfer(_ amount: String, of token: String, from owner: String, to recipient: String, chainID: String) async throws -> [DelegationTransaction] {
    let portal = try await connection.portal()

    // docs:start delegation-transfer
    let request = TransferFromRequest(chain: chainID, token: token, fromAddress: owner, toAddress: recipient, amount: amount)
    let response = try await portal.delegations.transferFrom(request: request)
    // docs:end delegation-transfer

    return transactions(evm: response.transactions, solana: response.encodedTransactions)
  }

  /// Signs and sends one of the transactions above, and returns its hash.
  func send(_ transaction: DelegationTransaction, chainID: String) async throws -> String {
    let portal = try await connection.portal()

    // docs:start delegation-send
    let response: PortalProviderResult
    switch transaction {
    case let .evm(transaction):
      response = try await portal.request(chainId: chainID, method: .eth_sendTransaction, params: [transaction])
    case let .solana(transaction):
      response = try await portal.request(chainId: chainID, method: .sol_signAndSendTransaction, params: [transaction])
    }
    guard let hash = response.result as? String else { throw TransactionError.noHash }
    // docs:end delegation-send

    return hash
  }

  // MARK: - In one call

  func approveAndSubmit(_ delegate: String, toSpend amount: String, of token: String, chainID: String) async throws -> SubmittedDelegation {
    let portal = try await connection.portal()
    let progress = ProgressLines()

    // docs:start delegation-approve-and-submit
    let request = ApproveDelegationRequest(chain: chainID, token: token, delegateAddress: delegate, amount: amount)
    let result = try await portal.delegations.approveAndSubmit(
      request: request, options: DelegationSubmitOptions(onProgress: { progress.add($0) })
    )
    // docs:end delegation-approve-and-submit

    return SubmittedDelegation(hashes: result.hashes, progress: progress.lines)
  }

  func revokeAndSubmit(_ delegate: String, token: String, chainID: String) async throws -> SubmittedDelegation {
    let portal = try await connection.portal()
    let progress = ProgressLines()

    // docs:start delegation-revoke-and-submit
    let request = RevokeDelegationRequest(chain: chainID, token: token, delegateAddress: delegate)
    let result = try await portal.delegations.revokeAndSubmit(
      request: request, options: DelegationSubmitOptions(onProgress: { progress.add($0) })
    )
    // docs:end delegation-revoke-and-submit

    return SubmittedDelegation(hashes: result.hashes, progress: progress.lines)
  }

  func transferAndSubmit(_ amount: String, of token: String, from owner: String, to recipient: String, chainID: String) async throws -> SubmittedDelegation {
    let portal = try await connection.portal()
    let progress = ProgressLines()

    // docs:start delegation-transfer-and-submit
    let request = TransferFromRequest(chain: chainID, token: token, fromAddress: owner, toAddress: recipient, amount: amount)
    let result = try await portal.delegations.transferAndSubmit(
      request: request, options: DelegationSubmitOptions(onProgress: { progress.add($0) })
    )
    // docs:end delegation-transfer-and-submit

    return SubmittedDelegation(hashes: result.hashes, progress: progress.lines)
  }

  /// A response has one kind or the other, depending on the network.
  private func transactions(evm: [ConstructedEipTransaction]?, solana: [String]?) -> [DelegationTransaction] {
    (evm ?? []).map(DelegationTransaction.evm) + (solana ?? []).map(DelegationTransaction.solana)
  }
}

struct SubmittedDelegation {
  let hashes: [String]
  /// What the SDK reported on the way, like "signing 1 of 1". Only the calls that submit report it.
  var progress: [String] = []
}

/// Keeps what `onProgress` reports.
private final class ProgressLines {
  private(set) var lines: [String] = []

  func add(_ progress: DelegationSubmitProgress) {
    lines.append("\(progress.step.rawValue) \(progress.index + 1) of \(progress.total)")
  }
}

protocol DelegationCalls {
  func status(of delegate: String, token: String, chainID: String) async throws -> DelegationStatusResponse
  func approve(_ delegate: String, toSpend amount: String, of token: String, chainID: String) async throws -> [DelegationTransaction]
  func revoke(_ delegate: String, token: String, chainID: String) async throws -> [DelegationTransaction]
  func transfer(_ amount: String, of token: String, from owner: String, to recipient: String, chainID: String) async throws -> [DelegationTransaction]
  func send(_ transaction: DelegationTransaction, chainID: String) async throws -> String
  func approveAndSubmit(_ delegate: String, toSpend amount: String, of token: String, chainID: String) async throws -> SubmittedDelegation
  func revokeAndSubmit(_ delegate: String, token: String, chainID: String) async throws -> SubmittedDelegation
  func transferAndSubmit(_ amount: String, of token: String, from owner: String, to recipient: String, chainID: String) async throws -> SubmittedDelegation
}
