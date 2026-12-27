//
//  SuitePlan.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

/// The part of a suite that one user runs.
struct SuitePart {
  let title: String
  let isAccountAbstracted: Bool
  let entries: [CatalogEntry]
  /// In a journey each use case needs the one before it, so the first that doesn't pass ends it.
  let isJourney: Bool
}

extension Catalog {
  /// What a suite runs: its journeys, then the use cases it runs on their own. Some of those need
  /// a normal account and some a smart one, so they are split between two users.
  func parts(of suite: Suite) -> [SuitePart] {
    let journeys = journeys.filter { $0.suites.contains(suite) }.map {
      SuitePart(title: $0.title, isAccountAbstracted: $0.account == .smart, entries: $0.useCases.compactMap(entry), isJourney: true)
    }
    let alone = useCases.filter { $0.suites.contains(suite) && $0.platforms.ios == .available }
    let normal = alone.filter { !$0.requires.contains(.abstractedAccount) }
    let smart = alone.filter { $0.requires.contains(.abstractedAccount) }
    return journeys + [
      SuitePart(title: "Normal account", isAccountAbstracted: false, entries: withWallet(normal), isJourney: false),
      SuitePart(title: "Smart account", isAccountAbstracted: true, entries: withWallet(smart), isJourney: false)
    ].filter { !$0.entries.isEmpty }
  }

  /// Each user starts without a wallet, so creating one comes first.
  private func withWallet(_ entries: [CatalogEntry]) -> [CatalogEntry] {
    guard !entries.isEmpty, let create = entry(CatalogEntry.createWallet) else { return entries }
    return [create] + entries.filter { $0.id != create.id }
  }
}

extension CatalogEntry {
  static let createWallet = "wallet.create"
}
