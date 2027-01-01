//
//  YieldAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Earning on a token through Yield.xyz. A yield is one place to put a token, like lending LINK to
/// Aave. `deposit` and `withdraw` do everything in one call. `enter`, `exit` and `manage` only write
/// the transactions, and the app signs, sends and reports each one.
struct YieldAPI: YieldCalls {
  let connection: PortalConnection

  // MARK: - Reads

  func discover(on chainID: String, limit: Int) async throws -> YieldXyzGetYieldsRawResponse {
    let portal = try await connection.portal()

    // docs:start yield-discover
    let request = YieldXyzGetYieldsRequest(network: chainID, limit: limit, sort: .statusEnterDesc)
    let response = try await portal.yield.yieldxyz.discover(request: request)
    // docs:end yield-discover

    return try answer(response.data?.rawResponse, response.error)
  }

  func positions(on chainID: String) async throws -> [YieldXyzGetBalancesItem] {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }

    // docs:start yield-positions
    let request = YieldXyzGetBalancesRequest(queries: [YieldXyzBalanceQuery(address: address, network: chainID)])
    let response = try await portal.yield.yieldxyz.getBalances(request: request)
    // docs:end yield-positions

    return try answer(response.data?.rawResponse.items, response.error)
  }

  /// What the wallet did so far, the latest first.
  func history(on chainID: String) async throws -> [YieldXyzEnterRawResponse] {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }

    // docs:start yield-history
    let request = YieldXyzGetHistoricalActionsRequest(address: address)
    let response = try await portal.yield.yieldxyz.getHistoricalActions(request: request)
    // docs:end yield-history

    return try answer(response.data?.rawResponse.items, response.error)
  }

  func transaction(_ id: String) async throws -> YieldXyzGetTransactionRawResponse {
    let portal = try await connection.portal()

    // docs:start yield-transaction
    let response = try await portal.yield.yieldxyz.getTransaction(transactionId: id)
    // docs:end yield-transaction

    return try answer(response.data?.rawResponse, response.error)
  }

  func validators(of yieldID: String) async throws -> [YieldXyzValidator] {
    let portal = try await connection.portal()

    // docs:start yield-validators
    let validators = try await portal.yield.getValidators(yieldId: yieldID)
    // docs:end yield-validators

    return validators
  }

  // MARK: - In one call

  /// `yieldID` says which yield. The SDK finds the wallet's address and the network by itself.
  func deposit(_ amount: String, into yieldID: String) async throws -> SubmittedYield {
    let portal = try await connection.portal()
    let progress = ProgressLines()

    // docs:start yield-deposit
    let params = YieldDepositParams(target: .yieldId(yieldID), amount: amount)
    let options = YieldSubmitOptions(onProgress: { progress.add($0.step.rawValue, $0.index, $0.total) })
    let result = try await portal.yield.yieldxyz.deposit(params: params, options: options)
    // docs:end yield-deposit

    return SubmittedYield(yieldID: result.yieldId, status: result.status, sent: SentTransactions(hashes: result.hashes, progress: progress.lines))
  }

  func withdraw(_ amount: String, from yieldID: String) async throws -> SubmittedYield {
    let portal = try await connection.portal()
    let progress = ProgressLines()

    // docs:start yield-withdraw
    let params = YieldWithdrawParams(target: .yieldId(yieldID), amount: amount)
    let options = YieldSubmitOptions(onProgress: { progress.add($0.step.rawValue, $0.index, $0.total) })
    let result = try await portal.yield.yieldxyz.withdraw(params: params, options: options)
    // docs:end yield-withdraw

    return SubmittedYield(yieldID: result.yieldId, status: result.status, sent: SentTransactions(hashes: result.hashes, progress: progress.lines))
  }

  // MARK: - Step by step

  func enter(_ yieldID: String, amount: String, chainID: String) async throws -> [YieldXyzActionTransaction] {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }

    // docs:start yield-enter
    let request = YieldXyzEnterRequest(yieldId: yieldID, address: address, arguments: YieldXyzEnterArguments(amount: amount))
    let response = try await portal.yield.yieldxyz.enter(request: request)
    // docs:end yield-enter

    return try answer(response.data?.rawResponse.transactions, response.error).inOrder
  }

  func exit(_ yieldID: String, amount: String, chainID: String) async throws -> [YieldXyzActionTransaction] {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }

    // docs:start yield-exit
    let request = YieldXyzExitRequest(yieldId: yieldID, address: address, arguments: YieldXyzEnterArguments(amount: amount))
    let response = try await portal.yield.yieldxyz.exit(request: request)
    // docs:end yield-exit

    return try answer(response.data?.rawResponse.transactions, response.error).inOrder
  }

  /// Does something that a position offers, like claiming its rewards.
  func manage(_ pending: YieldXyzBalancePendingAction, of yieldID: String, chainID: String) async throws -> [YieldXyzActionTransaction] {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else { throw SigningError.noAddress(chainID: chainID) }

    // docs:start yield-manage
    let request = YieldXyzManageYieldRequest(yieldId: yieldID, address: address, action: pending.type, passthrough: pending.passthrough)
    let response = try await portal.yield.yieldxyz.manage(request: request)
    // docs:end yield-manage

    return try answer(response.data?.rawResponse.transactions, response.error).inOrder
  }

  /// Signs and sends one of the transactions above, and tells Yield.xyz its hash.
  func send(_ transaction: YieldXyzActionTransaction, chainID: String) async throws -> String {
    let portal = try await connection.portal()

    // docs:start yield-send
    guard let json = transaction.unsignedTransaction else { throw YieldError.nothingToSign(transaction.title) }
    let unsigned = try JSONDecoder().decode(UnsignedTransaction.self, from: Data(json.utf8))
    let param = ETHTransactionParam(from: unsigned.from, to: unsigned.to, value: unsigned.value ?? "0x0", data: unsigned.data ?? "0x")
    let response = try await portal.request(chainId: chainID, method: .eth_sendTransaction, params: [param])
    guard let hash = response.result as? String else { throw TransactionError.noHash }
    _ = try await portal.yield.yieldxyz.track(transactionId: transaction.id, txHash: hash)
    // docs:end yield-send

    return hash
  }

  /// What Yield.xyz writes for the wallet to sign.
  private struct UnsignedTransaction: Decodable {
    let from: String
    let to: String
    let value: String?
    let data: String?
  }

  /// Yield.xyz can refuse without an error being thrown. The reason is then in the response.
  private func answer<Answer>(_ answer: Answer?, _ error: String?) throws -> Answer {
    guard let answer else { throw YieldError.refused(error) }
    return answer
  }
}

private extension Array where Element == YieldXyzActionTransaction {
  /// Each one needs the one before it, like a deposit that needs its approval.
  var inOrder: Self { sorted { $0.stepIndex < $1.stepIndex } }
}

struct SubmittedYield {
  let yieldID: String
  let status: YieldSubmitResultStatus
  let sent: SentTransactions
}

enum YieldError: LocalizedError {
  case refused(String?)
  case nothingToSign(String)

  var errorDescription: String? {
    switch self {
    case let .refused(reason): return "Yield.xyz refused: \(reason ?? "the response has no reason")"
    case let .nothingToSign(title): return "\(title) has nothing to sign"
    }
  }
}

protocol YieldCalls {
  func discover(on chainID: String, limit: Int) async throws -> YieldXyzGetYieldsRawResponse
  func positions(on chainID: String) async throws -> [YieldXyzGetBalancesItem]
  func history(on chainID: String) async throws -> [YieldXyzEnterRawResponse]
  func transaction(_ id: String) async throws -> YieldXyzGetTransactionRawResponse
  func validators(of yieldID: String) async throws -> [YieldXyzValidator]
  func deposit(_ amount: String, into yieldID: String) async throws -> SubmittedYield
  func withdraw(_ amount: String, from yieldID: String) async throws -> SubmittedYield
  func enter(_ yieldID: String, amount: String, chainID: String) async throws -> [YieldXyzActionTransaction]
  func exit(_ yieldID: String, amount: String, chainID: String) async throws -> [YieldXyzActionTransaction]
  func manage(_ pending: YieldXyzBalancePendingAction, of yieldID: String, chainID: String) async throws -> [YieldXyzActionTransaction]
  func send(_ transaction: YieldXyzActionTransaction, chainID: String) async throws -> String
}
