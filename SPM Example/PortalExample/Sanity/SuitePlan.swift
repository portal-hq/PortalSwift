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
  /// False for a journey that signs in itself.
  var needsSignUp = true
  /// The prepared test user that runs it. `nil` when a new user does.
  var role: String?
  /// True for a delegation, where a second user spends what the first one approved.
  var needsTwoUsers = false
  /// The SDK options it runs with. `nil` for the ones that are set.
  var settings: Journey.Settings?
  var entries: [CatalogEntry]
  /// In a journey each use case needs the one before it, so the first that doesn't pass ends it.
  let isJourney: Bool

  func isNeededByTheRest(_ entry: CatalogEntry) -> Bool { isJourney || entry.id == CatalogEntry.createWallet }

  /// The part with only these use cases, or `nil` if it has none of them. A journey stays whole.
  func limited(to ids: Set<String>) -> SuitePart? {
    let kept = entries.filter { ids.contains($0.id) }
    guard !kept.isEmpty else { return nil }
    var part = self
    if !isJourney { part.entries = kept }
    return part
  }
}

private extension Suite {
  /// The suites whose use cases it runs on their own. Full runs all that Quick does, and more.
  var included: Set<Suite> { self == .full ? [.quick, .full] : [self] }
}

extension Catalog {
  /// What a suite runs: its journeys, then the use cases it runs on their own. Some of those need
  /// a normal account, some a smart one and some a prepared user, so they are split between users.
  func parts(of suite: Suite) -> [SuitePart] {
    let journeys = journeys.filter { $0.suites.contains(suite) && $0.platforms?.contains("ios") != false }.map {
      let entries = $0.useCases.compactMap(entry)
      return SuitePart(
        title: $0.title, isAccountAbstracted: $0.account == .smart, needsSignUp: $0.account != .none,
        role: entries.lazy.compactMap(\.role).first, needsTwoUsers: $0.account == .pair, settings: $0.settings, entries: entries, isJourney: true
      )
    }
    let all = useCases.filter { !suite.included.isDisjoint(with: $0.suites) && $0.platforms == .available }
    let prepared = Dictionary(grouping: all.filter { $0.role != nil }) { $0.role ?? "" }
    let alone = all.filter { $0.role == nil }
    let normal = alone.filter { !$0.requires.contains(.abstractedAccount) }
    let smart = alone.filter { $0.requires.contains(.abstractedAccount) }
    return journeys + [
      SuitePart(title: "Normal account", isAccountAbstracted: false, entries: withWallet(normal), isJourney: false),
      SuitePart(title: "Smart account", isAccountAbstracted: true, entries: withWallet(smart), isJourney: false)
    ].filter { !$0.entries.isEmpty } + prepared.sorted { $0.key < $1.key }.map { role, entries in
      SuitePart(title: "\(role.capitalized) user", isAccountAbstracted: false, role: role, entries: entries, isJourney: false)
    }
  }

  /// Each user starts without a wallet and without funds, so getting them comes first.
  private func withWallet(_ entries: [CatalogEntry]) -> [CatalogEntry] {
    guard !entries.isEmpty else { return entries }
    let needsFunds = entries.contains { $0.requires.contains(where: \.isFunds) }
    let first = [CatalogEntry.createWallet, needsFunds ? CatalogEntry.fundWallet : nil].compactMap { $0 }
    return first.compactMap(entry) + entries.filter { !first.contains($0.id) }
  }
}

extension CatalogEntry {
  static let createWallet = "wallet.create"
  static let fundWallet = "send.fundWallet"
  /// What every new user does first.
  static let setUp: Set = [createWallet, fundWallet]
  /// What asks the faucet for money, and what gives the rest of it back.
  static let fromFaucet: Set = [fundWallet, "yield.fundWallet", "send.receiveTestnet"]
  static let returnFunds = "send.returnFunds"

  /// The prepared test user it needs.
  var role: String? {
    requires.lazy.compactMap { if case let .role(role) = $0 { return role } else { return nil } }.first
  }
}
