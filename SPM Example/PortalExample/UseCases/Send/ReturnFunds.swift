//
//  ReturnFunds.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Sends what is left of the faucet's money back to the wallet that gave it. The faucet's own transfer
/// says which one that is, so this works on every test network and in every environment.
struct ReturnFunds: UseCase {
  let id = "send.returnFunds"
  let assets: AssetCalls
  let transactions: TransactionCalls
  let gas: GasCalls
  let memory: FaucetMemory
  /// Nothing is ever sent on another network.
  let testNetworks: Set<String>

  /// What the fee and an open account on Solana need at least, in SOL.
  private static let solanaReserve: Decimal = 0.001

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    var returned: [[String: String]] = [], kept: [[String: String]] = []
    // The native coin pays for the transfers, so it goes last.
    let gifts = try await giftsOfThisWallet()
    try await run.each((gifts.filter { !$0.isNative } + gifts.filter(\.isNative)).map { gift in
      ("\(gift.token) on \(gift.network)", {
        let transfer = try await transactions.details(of: gift.txHash, on: gift.network)
        func keep(_ reason: String) { kept.append(["network": gift.network, "token": gift.token, "reason": reason]) }
        guard let faucet = transfer.sender, TransactionOutcome(transfer) == .success else {
          return keep("The faucet's transfer didn't arrive")
        }
        guard let amount = try await left(of: gift) else { return keep("Nothing is left that is worth its fee") }
        let hash = try await send("\(amount)", of: gift, to: faucet)
        memory.forget(gift)
        returned.append(["network": gift.network, "token": gift.token, "amount": "\(amount)", "to": faucet, "txHash": hash])
      })
    })
    return UseCaseOutput(["returned": returned, "kept": kept])
  }

  private func send(_ amount: String, of gift: FaucetMemory.Gift, to faucet: String) async throws -> String {
    let network = gift.network
    let paysGas = gift.isOnEVM ? try await gas.transferFee(on: network) > 0 : false
    let before = paysGas ? try await gas.balance(on: network) : 0
    let hash = try await assets.send(amount, of: gift.isNative ? "NATIVE" : gift.token, to: faucet, chainID: network).txHash
    try await transactions.waitForSuccess(of: hash, chainID: network)
    // The next transfer sends what is left, so it has to see what this one cost.
    if paysGas { _ = try await gas.balance(on: network, after: before) }
    return hash
  }

  private func giftsOfThisWallet() async throws -> [FaucetMemory.Gift] {
    var found: [FaucetMemory.Gift] = []
    for gift in memory.gifts where testNetworks.contains(gift.network) {
      if try await assets.address(on: gift.network) == gift.wallet { found.append(gift) }
    }
    return found
  }

  /// Never more than the faucet gave, because the wallet can hold money of its own. `nil` if nothing is
  /// left, or if sending it costs more than it is.
  private func left(of gift: FaucetMemory.Gift) async throws -> Decimal? {
    var balance: Decimal, fee: Decimal = 0
    if gift.isNative, gift.isOnEVM {
      let unit = pow(Decimal(10), 18)
      balance = try await gas.balance(on: gift.network) / unit
      fee = try await gas.transferFee(on: gift.network) / unit
    } else {
      let held = try await assets.allAssets(on: gift.network)
      let amount = gift.isNative ? held.nativeBalance?.balance : held.tokenBalances?.first { $0.symbol == gift.token }?.balance
      balance = amount.flatMap { Decimal(string: $0) } ?? 0
      fee = gift.isNative ? Self.solanaReserve : 0
    }
    var left = min(balance - fee, Decimal(string: gift.amount) ?? 0), rounded = Decimal()
    NSDecimalRound(&rounded, &left, 6, .down)
    return rounded > fee ? rounded : nil
  }
}

private extension FaucetMemory.Gift {
  var isNative: Bool { ["NATIVE", "MON", "ETH", "SOL"].contains(token) }
  var isOnEVM: Bool { network.hasPrefix("eip155:") }
}

extension TransactionLookupResponse {
  /// The wallet that signed it.
  var sender: String? {
    evmTransaction?.from ?? solanaTransaction?.transactionDetails?.transaction?.message?.accountKeys?.first
  }
}
