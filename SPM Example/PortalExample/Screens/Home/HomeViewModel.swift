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
  }

  @Published var search = ""
  @Published private(set) var state = AppState()
  @Published private(set) var wallet = WalletState()
  @Published private(set) var isRefreshing = false

  private let catalog: Catalog
  private let walletStatus: WalletStatus
  private let session: SessionStore
  private let router: AppRouter

  init(catalog: Catalog, appState: AppStateStore, wallet: WalletStatus, session: SessionStore, router: AppRouter) {
    self.catalog = catalog
    walletStatus = wallet
    self.session = session
    self.router = router
    appState.$state.assign(to: &$state)
    wallet.updates.assign(to: &$wallet)
  }

  var isSignedIn: Bool { state.account != .none }

  var sections: [Section] {
    catalog.sections.compactMap { section in
      let rows = section.groups.filter(matchesSearch).map(row)
      return rows.isEmpty ? nil : Section(title: section.title, rows: rows)
    }
  }

  func refresh() async {
    isRefreshing = true
    await walletStatus.refreshWallet()
    isRefreshing = false
  }

  func open(_ row: Row) { router.open(.group(row.id)) }

  func signInOrOut() {
    session.signOut()
    router.show(.signIn)
  }

  private func row(for group: Catalog.Group) -> Row {
    let entries = catalog.entries(in: group.id)
    guard !entries.isEmpty else {
      return Row(id: group.id, title: group.title, detail: "Not available yet", isAvailable: false)
    }
    let reasons = entries.compactMap { $0.lockReason(in: state) }
    let isLocked = reasons.count == entries.count
    return Row(id: group.id, title: group.title, detail: isLocked ? reasons[0] : "\(entries.count)", isAvailable: true)
  }

  /// A group matches by its own name, or by the name of something in it.
  private func matchesSearch(_ group: Catalog.Group) -> Bool {
    let text = search.trimmingCharacters(in: .whitespaces)
    let names = [group.title] + catalog.entries(in: group.id).map(\.title)
    return text.isEmpty || names.contains { $0.localizedCaseInsensitiveContains(text) }
  }
}
