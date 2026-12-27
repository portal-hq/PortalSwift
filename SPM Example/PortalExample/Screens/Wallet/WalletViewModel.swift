//
//  WalletViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Combine
import Foundation

@MainActor
final class WalletViewModel: ObservableObject {
  struct NetworkRow: Identifiable {
    let network: Network
    let balance: BalanceStore.Balance
    var id: String { network.id }
  }

  @Published private(set) var state = AppState()
  @Published private(set) var wallet = WalletState()
  @Published private(set) var isRefreshing = false
  @Published private var balances: [String: BalanceStore.Balance] = [:]

  private let networks: [Network]
  private let walletStatus: WalletStatus
  private let balanceStore: BalanceStore
  private let session: SessionStore
  private let router: AppRouter

  init(
    networks: [Network], appState: AppStateStore, wallet: WalletStatus, balances: BalanceStore, session: SessionStore, router: AppRouter
  ) {
    self.networks = networks
    walletStatus = wallet
    balanceStore = balances
    self.session = session
    self.router = router
    appState.$state.assign(to: &$state)
    wallet.updates.assign(to: &$wallet)
    balances.$balances.assign(to: &$balances)
  }

  /// Every network the wallet has an address on. A new one in the networks list shows up by itself.
  var rows: [NetworkRow] {
    networks.filter(wallet.hasAddress).map { NetworkRow(network: $0, balance: balances[$0.id] ?? .loading) }
  }

  func refresh() async {
    guard !isRefreshing else { return }
    isRefreshing = true
    await walletStatus.refreshWallet()
    await balanceStore.load(networks.filter(wallet.hasAddress))
    isRefreshing = false
  }

  func create() { router.open(.useCase("wallet.create")) }
  func fund() { router.open(.useCase("send.receiveTestnet")) }
  func signIn() { router.show(.signIn) }

  func signOut() {
    session.signOut()
    router.show(.signIn)
  }
}

extension WalletState {
  func hasAddress(on network: Network) -> Bool { addresses.contains { $0.id == network.family } }
}
