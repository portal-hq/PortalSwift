//
//  TransactionsAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Building, checking, sending and looking up transactions.
struct TransactionsAPI: TransactionCalls {
  let connection: PortalConnection

  /// Lets Portal write the transaction for a transfer on an EVM network.
  func buildEVM(_ amount: String, of token: String, to recipient: String, chainID: String) async throws -> BuildEip115TransactionResponse {
    let portal = try await connection.portal()

    // docs:start build-eip155-transaction
    let params = BuildTransactionParam(to: recipient, token: token, amount: amount)
    let response = try await portal.buildEip155Transaction(chainId: chainID, params: params)
    // docs:end build-eip155-transaction

    if let error = response.error { throw TransactionError.notBuilt(error) }
    return response
  }

  /// The same for Solana.
  func buildSolana(_ amount: String, of token: String, to recipient: String, chainID: String) async throws -> BuildSolanaTransactionResponse {
    let portal = try await connection.portal()

    // docs:start build-solana-transaction
    let params = BuildTransactionParam(to: recipient, token: token, amount: amount)
    let response = try await portal.buildSolanaTransaction(chainId: chainID, params: params)
    // docs:end build-solana-transaction

    if let error = response.error { throw TransactionError.notBuilt(error) }
    return response
  }

  /// Signs and sends a transaction, and returns its hash.
  func send(_ transaction: Eip115Transaction, chainID: String) async throws -> String {
    let portal = try await connection.portal()

    // docs:start send-transaction
    let response = try await portal.request(chainId: chainID, method: .eth_sendTransaction, params: [transaction])
    guard let hash = response.result as? String else { throw TransactionError.noHash }
    // docs:end send-transaction

    return hash
  }

  /// The same, with a key that makes sure the network gets this transaction only once.
  func send(_ transaction: Eip115Transaction, chainID: String, idempotencyKey: String) async throws -> String {
    let portal = try await connection.portal()

    // docs:start send-transaction-once
    // Every retry uses the same key. Portal then refuses to send the transaction a second time.
    let response = try await portal.request(
      chainId: chainID, method: .eth_sendTransaction, params: [transaction], options: RequestOptions(idempotencyKey: idempotencyKey)
    )
    guard let hash = response.result as? String else { throw TransactionError.noHash }
    // docs:end send-transaction-once

    return hash
  }

  /// What would change in the wallet if the transaction were sent. Nothing is sent. New code uses
  /// `evaluateTransaction`, as below.
  @available(*, deprecated)
  func simulate(value: String, to recipient: String, chainID: String) async throws -> SimulatedTransaction {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }

    // docs:start simulate-transaction
    let transaction = ["from": address, "to": recipient, "value": value]
    let result = try await portal.simulateTransaction(chainID, from: transaction)
    // docs:end simulate-transaction

    return result
  }

  /// Asks if a transaction looks like a scam, what it would change, or both.
  func evaluate(value: String, to recipient: String, operation: String, chainID: String) async throws -> BlockaidValidateTrxRes {
    let portal = try await connection.portal()

    // docs:start evaluate-transaction
    let transaction = EvaluateTransactionParam(
      to: recipient, value: value, data: nil, maxFeePerGas: nil, maxPriorityFeePerGas: nil, gas: nil, gasPrice: nil
    )
    let result = try await portal.evaluateTransaction(
      chainId: chainID, transaction: transaction, operationType: EvaluateTransactionOperationType(rawValue: operation)
    )
    // docs:end evaluate-transaction

    return result
  }

  /// The wallet's own transactions on one network, the newest first.
  func history(on chainID: String, limit: Int) async throws -> [FetchedTransaction] {
    let portal = try await connection.portal()

    // docs:start get-transactions
    let transactions = try await portal.getTransactions(chainID, limit: limit, offset: 0, order: .DESC)
    // docs:end get-transactions

    return transactions
  }

  /// Looks up anyone's transaction. `chain` is Portal's name of the network, like `monad-testnet`, or
  /// its chain ID.
  func details(of hash: String, on chain: String) async throws -> TransactionLookupResponse {
    let portal = try await connection.portal()

    // docs:start get-transaction-details
    let response = try await portal.getTransactionDetails(chain: chain, signature: hash)
    // docs:end get-transaction-details

    return response.data
  }

  /// Reads a transaction from a Solana node, with the node's own method.
  func solanaTransaction(_ signature: String, chainID: String) async throws -> NodeAnswer {
    let portal = try await connection.portal()

    // docs:start sol-get-transaction
    let response = try await portal.request(chainId: chainID, method: .sol_getTransaction, params: [signature])
    // docs:end sol-get-transaction

    return NodeAnswer(response.result)
  }

  /// Waits until the network has put a transaction in a block, and says if it worked there.
  func outcome(of hash: String, chainID: String) async throws -> TransactionOutcome {
    while true {
      // A transaction that was just sent isn't known everywhere yet, so an error means "not yet".
      // The use case's time limit ends this.
      if let outcome = try? await TransactionOutcome(details(of: hash, on: chainID)) { return outcome }
      try await Task.sleep(nanoseconds: 2_000_000_000)
    }
  }
}

enum TransactionOutcome: String {
  case success, failed

  /// `nil` while the network hasn't decided.
  init?(_ details: TransactionLookupResponse) {
    let worked: Bool
    if let operation = details.evmUserOperation {
      guard let success = operation.success else { return nil }
      worked = success
    } else if let status = details.evmTransaction?.status {
      worked = ["0x1", "1", "success"].contains(status)
    } else if let solana = details.solanaTransaction {
      worked = solana.error == nil
    } else if let bitcoin = details.bitcoinTransaction {
      // Blocks take long on Bitcoin. Being accepted by the network is enough here.
      worked = !bitcoin.txid.isEmpty
    } else {
      return nil
    }
    self = worked ? .success : .failed
  }
}

/// The transactions of one action, like an approval and the deposit that needs it.
struct SentTransactions {
  let hashes: [String]
  /// What the SDK reported on the way, like "signing 1 of 1". Only the calls that submit report it.
  var progress: [String] = []
}

/// Keeps what an `onProgress` of the SDK reports.
final class ProgressLines {
  private(set) var lines: [String] = []

  /// A step that belongs to the whole trade has no index.
  func add(_ step: String, _ index: Int?, _ total: Int?) {
    guard let index, let total else { return lines.append(step) }
    lines.append("\(step) \(index + 1) of \(total)")
  }
}

enum TransactionError: LocalizedError {
  case notBuilt(String)
  case noHash
  case rejected(hash: String)

  var errorDescription: String? {
    switch self {
    case let .notBuilt(reason): return "Portal couldn't build the transaction: \(reason)"
    case .noHash: return "The SDK returned no transaction hash"
    case let .rejected(hash): return "The network rejected the transaction \(hash)"
    }
  }
}

extension TransactionCalls {
  /// Waits like `outcome`, for a caller that can only go on if the transaction worked.
  func waitForSuccess(of hash: String, chainID: String) async throws {
    guard try await outcome(of: hash, chainID: chainID) == .success else { throw TransactionError.rejected(hash: hash) }
  }
}

protocol TransactionCalls {
  func buildEVM(_ amount: String, of token: String, to recipient: String, chainID: String) async throws -> BuildEip115TransactionResponse
  func buildSolana(_ amount: String, of token: String, to recipient: String, chainID: String) async throws -> BuildSolanaTransactionResponse
  func send(_ transaction: Eip115Transaction, chainID: String) async throws -> String
  func send(_ transaction: Eip115Transaction, chainID: String, idempotencyKey: String) async throws -> String
  func simulate(value: String, to recipient: String, chainID: String) async throws -> SimulatedTransaction
  func evaluate(value: String, to recipient: String, operation: String, chainID: String) async throws -> BlockaidValidateTrxRes
  func history(on chainID: String, limit: Int) async throws -> [FetchedTransaction]
  func details(of hash: String, on chain: String) async throws -> TransactionLookupResponse
  func solanaTransaction(_ signature: String, chainID: String) async throws -> NodeAnswer
  func outcome(of hash: String, chainID: String) async throws -> TransactionOutcome
}
