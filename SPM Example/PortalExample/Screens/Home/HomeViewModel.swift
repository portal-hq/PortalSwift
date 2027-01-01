//
//  HomeViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

@MainActor
final class HomeViewModel: ObservableObject {
  struct Section: Identifiable {
    let title: String
    let rows: [Row]
    var id: String { title }
  }

  struct Row: Identifiable {
    let id: String
    let title: String
    /// How many use cases the group has, or why it can't be used.
    let detail: String
    let isAvailable: Bool
    /// True when something in it can be used right now.
    let isOpen: Bool
    var screen: Catalog.Group.Screen?
  }

  @Published var search = ""
  @Published private(set) var state = AppState()
  @Published private(set) var wallet = WalletState()
  @Published private(set) var isRefreshing = false
  /// What the wallet holds on the main network.
  @Published private(set) var balance: BalanceStore.Balance?

  let network: Network
  private let catalog: Catalog
  private let walletStatus: WalletStatus
  private let balances: BalanceStore
  private let session: SessionStore
  private let router: AppRouter

  init(
    catalog: Catalog, network: Network, appState: AppStateStore, wallet: WalletStatus, balances: BalanceStore,
    session: SessionStore, router: AppRouter
  ) {
    self.catalog = catalog
    self.network = network
    walletStatus = wallet
    self.balances = balances
    self.session = session
    self.router = router
    appState.$state.assign(to: &$state)
    wallet.updates.assign(to: &$wallet)
    balances.$balances.map { $0[network.id] }.assign(to: &$balance)
  }

  var isSignedIn: Bool { state.account != .none }

  /// Signed out, what still works comes first.
  var sections: [Section] {
    let all = catalog.sections.map { Section(title: $0.title, rows: $0.groups.filter(matchesSearch).map(row)) }
    guard !isSignedIn else { return all.filter { !$0.rows.isEmpty } }
    let open = Section(title: "Open without sign in", rows: all.flatMap(\.rows).filter(\.isOpen))
    let locked = all.map { Section(title: $0.title, rows: $0.rows.filter { !$0.isOpen }) }
    return ([open] + locked).filter { !$0.rows.isEmpty }
  }

  var address: WalletState.Address? { wallet.addresses.first { $0.id == network.family } }

  func refresh() async {
    guard isSignedIn, !isRefreshing else { return }
    isRefreshing = true
    await walletStatus.refreshWallet()
    if wallet.hasAddress(on: network) { await balances.load([network]) }
    isRefreshing = false
  }

  func open(_ row: Row) {
    switch row.screen {
    case .logs: router.isShowingLogs = true
    case .sanity: router.open(.sanity)
    case .settings: router.open(.settings)
    case .clientAuth: router.open(.clientAuth)
    case nil: router.open(.group(row.id))
    }
  }

  func openWallet() { router.open(.wallet) }

  func signInOrOut() {
    session.signOut()
    router.show(.signIn)
  }

  private func row(for group: Catalog.Group) -> Row {
    let entries = catalog.entries(in: group.id)
    guard !entries.isEmpty else {
      // A tool of the app itself has a screen and no use cases.
      let isTool = group.screen != nil
      return Row(
        id: group.id, title: group.title, detail: isTool ? "" : "Not available yet", isAvailable: isTool, isOpen: isTool, screen: group.screen
      )
    }
    let isLocked = entries.allSatisfy { $0.lockReason(in: state) != nil }
    // What this app doesn't have yet says nothing about the rest of the group.
    let first = entries.first { $0.platforms == .available } ?? entries[0]
    let detail = isLocked ? first.lockReason(in: state) : nil
    return Row(
      id: group.id, title: group.title, detail: detail ?? "\(entries.count)", isAvailable: true, isOpen: !isLocked,
      screen: group.screen
    )
  }

  /// A group matches by its own name, or by the name of something in it.
  private func matchesSearch(_ group: Catalog.Group) -> Bool {
    let text = search.trimmingCharacters(in: .whitespaces)
    let names = [group.title] + catalog.entries(in: group.id).map(\.title)
    return text.isEmpty || names.contains { $0.localizedCaseInsensitiveContains(text) }
  }
}
