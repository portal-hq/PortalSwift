//
//  BlockaidUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

func blockaidUseCases(_ blockaid: BlockaidCalls) -> [UseCase] {
  [
    SingleCall("blockaid.scanEvmTx") {
      try await blockaid.scanTransaction(
        from: $0.input("from"), to: $0.input("to"), data: $0.input("data"), value: $0.input("value"), chainID: $0.input("network")
      )
    },
    SingleCall("blockaid.scanSolanaTx") {
      try await blockaid.scanSolanaTransaction($0.input("transaction"), account: $0.input("account"), chainID: $0.input("network"))
    },
    SingleCall("blockaid.scanAddress") { try await blockaid.scanAddress($0.input("address"), chainID: $0.input("network")) },
    SingleCall("blockaid.scanTokens") { try await ["tokens": blockaid.scanTokens($0.list("contracts"), chainID: $0.input("network"))] },
    SingleCall("blockaid.scanUrl") { try await blockaid.scanURL($0.input("url")) }
  ]
}
