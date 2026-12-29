//
//  ActionMemory.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// What it takes to go on with a Perps or Borrow action that failed halfway: the hash of every
/// transaction that was already sent. An app has to keep these after it is closed too, because a
/// transaction that is sent a second time costs the user money.
final class ActionMemory: @unchecked Sendable {
  private static let hashesKey = "actions.sentHashes"
  private static let withoutKeyKey = "actions.withoutIdempotencyKey"
  private let store: UserDefaults
  private let lock = NSLock()

  init(store: UserDefaults) {
    self.store = store
  }

  /// By transaction ID.
  var hashes: [String: String] { store.dictionary(forKey: Self.hashesKey) as? [String: String] ?? [:] }

  func keep(hash: String, of transactionID: String) {
    change { hashes, _ in hashes[transactionID] = hash }
  }

  /// The network refused the transaction, so it has to be signed again. Portal knows its idempotency
  /// key and would refuse the second try, so that one goes without a key.
  func signAgain(_ transactionID: String) {
    change { hashes, withoutKey in
      hashes[transactionID] = nil
      withoutKey.insert(transactionID)
    }
  }

  func canUseIdempotencyKeys(for transactionIDs: [String]) -> Bool {
    Set(store.stringArray(forKey: Self.withoutKeyKey) ?? []).isDisjoint(with: transactionIDs)
  }

  /// The action is done.
  func forget(_ transactionIDs: [String]) {
    change { hashes, withoutKey in
      transactionIDs.forEach { hashes[$0] = nil }
      withoutKey.subtract(transactionIDs)
    }
  }

  private func change(_ edit: (inout [String: String], inout Set<String>) -> Void) {
    lock.lock()
    defer { lock.unlock() }
    var hashes = hashes
    var withoutKey = Set(store.stringArray(forKey: Self.withoutKeyKey) ?? [])
    edit(&hashes, &withoutKey)
    store.set(hashes, forKey: Self.hashesKey)
    store.set(withoutKey.sorted(), forKey: Self.withoutKeyKey)
  }
}
