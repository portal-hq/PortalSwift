//
//  FaucetMemory.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// What the faucet gave to the wallets of this device, so it can go back later, also after the app was
/// closed. One use case runs at a time, so nothing else changes it in between.
final class FaucetMemory: @unchecked Sendable {
  struct Gift: Codable, Equatable {
    let wallet: String
    let network: String
    let token: String
    let amount: String
    let txHash: String
  }

  private static let key = "faucet.gifts"
  /// A wallet that is gone never gives its money back, so the oldest gifts are forgotten.
  private static let most = 100
  private let store: UserDefaults

  init(store: UserDefaults) {
    self.store = store
  }

  /// The oldest first.
  private(set) var gifts: [Gift] {
    get { store.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Gift].self, from: $0) } ?? [] }
    set { store.set(try? JSONEncoder().encode(newValue.suffix(Self.most)), forKey: Self.key) }
  }

  func keep(_ gift: Gift) { gifts.append(gift) }

  func forget(_ gift: Gift) { gifts.removeAll { $0 == gift } }
}
