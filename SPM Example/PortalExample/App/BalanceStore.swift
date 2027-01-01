//
//  BalanceStore.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// The balances of the signed-in wallet as they were last read. Home and Wallet show the same ones.
@MainActor
final class BalanceStore: ObservableObject {
  enum Balance: Equatable {
    case loading, failed
    case loaded(NetworkAssets)
  }

  /// By network. An amount stays while a newer one loads.
  @Published private(set) var balances: [String: Balance] = [:]

  private let assets: AssetCalls
  private let log: AppLog
  /// Changes with the user, so an answer that arrives late can't show up for the next one.
  private var owner = UUID()

  init(assets: AssetCalls, log: AppLog) {
    self.assets = assets
    self.log = log
  }

  /// Reads the networks side by side. One that fails doesn't hold back the others.
  func load(_ networks: [Network]) async {
    let owner = owner
    for network in networks where balances[network.id] == nil {
      balances[network.id] = .loading
    }
    await withTaskGroup(of: (String, Balance).self) { group in
      for network in networks {
        group.addTask { [self] in await (network.id, read(network)) }
      }
      for await (id, balance) in group where owner == self.owner {
        balances[id] = balance
      }
    }
  }

  /// The network's own coin, as text.
  func nativeText(on network: Network) -> String {
    guard case let .loaded(assets) = balances[network.id] else { return "Unknown" }
    return assets.tokens.first.map { "\($0.amount) \($0.symbol)" } ?? "0"
  }

  func clear() {
    owner = UUID()
    balances = [:]
  }

  private func read(_ network: Network) async -> Balance {
    do {
      return try await .loaded(assets.assets(on: network.id))
    } catch {
      log.write(.error, .app, "Couldn't read the balance on \(network.name). \(error.displayType): \(error.displayMessage)")
      return .failed
    }
  }
}
