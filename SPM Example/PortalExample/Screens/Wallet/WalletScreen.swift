//
//  WalletScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// Everything about the signed-in user's wallet: its state, its addresses and what it holds.
struct WalletScreen: View {
  @StateObject private var model: WalletViewModel

  init(model: @autoclosure @escaping () -> WalletViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    AppScreen(title: "Wallet") {
      if model.state.account == .none {
        note("Sign in to see a wallet.")
        Button("Sign in") { model.signIn() }
          .buttonStyle(PrimaryButtonStyle())
          .accessibilityIdentifier("wallet.signIn")
      } else {
        wallet
        Button("Sign out") { model.signOut() }
          .buttonStyle(LinkButtonStyle())
          .frame(maxWidth: .infinity)
          .accessibilityIdentifier("wallet.signOut")
      }
    }
    // Also when coming back from a use case, which may have changed the wallet.
    .onAppear { Task { await model.refresh() } }
  }

  @ViewBuilder private var wallet: some View {
    if let problem = model.state.walletProblem {
      Notice(tone: .danger, title: "Couldn't load the wallet", message: problem)
      refreshButton
    } else if model.state.isLoading {
      note("Loading the wallet…")
    } else if model.wallet.addresses.isEmpty {
      note("This user has no wallet yet.")
      Button("Create wallet") { model.create() }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("wallet.create")
    } else {
      SectionTitle(text: "Wallet state")
      WalletStateCard(wallet: model.wallet)
      SectionTitle(text: "Addresses")
      addresses
      HStack {
        SectionTitle(text: "Balances and assets")
        refreshButton
      }
      ForEach(model.rows) { NetworkCard(network: $0.network, balance: $0.balance) }
      Button("Fund from faucet") { model.fund() }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("wallet.fund")
    }
  }

  private var addresses: some View {
    Card {
      ForEach(model.wallet.addresses) { address in
        if address.id != model.wallet.addresses.first?.id { RowDivider() }
        KeyValueRow(label: address.name, value: address.value, isCode: true, canCopy: true)
          .accessibilityElement(children: .contain)
          .accessibilityIdentifier("wallet.address.\(address.id)")
      }
    }
  }

  private var refreshButton: some View {
    Button(model.isRefreshing ? "Refreshing…" : "Refresh") { Task { await model.refresh() } }
      .buttonStyle(LinkButtonStyle())
      .disabled(model.isRefreshing)
      .accessibilityIdentifier("wallet.refresh")
  }

  private func note(_ text: String) -> some View {
    Text(text).font(PortalFont.body).foregroundColor(PortalColor.muted)
  }
}

private struct WalletStateCard: View {
  let wallet: WalletState

  var body: some View {
    Card {
      row("On this device", isYes: wallet.isOnDevice)
      RowDivider()
      KeyValueRow(label: "Backed up", value: wallet.backupMethods.isEmpty ? "No" : wallet.backupMethods.joined(separator: ", "))
      RowDivider()
      row("Recoverable", isYes: !wallet.backupMethods.isEmpty)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("wallet.state")
  }

  private func row(_ label: String, isYes: Bool) -> some View {
    HStack {
      Text(label).font(PortalFont.row).foregroundColor(PortalColor.muted)
      Spacer()
      StatusBadge(tone: isYes ? .success : .neutral, text: isYes ? "Yes" : "No")
    }
    .padding(.horizontal, PortalSpace.l)
    .frame(minHeight: 40)
    .accessibilityElement(children: .combine)
  }
}

/// What the wallet holds on one network.
private struct NetworkCard: View {
  let network: Network
  let balance: BalanceStore.Balance

  var body: some View {
    Card {
      HStack {
        CardTitle(text: network.name)
        Spacer()
        if !network.isTestnet { Tag(text: "Mainnet").padding(.trailing, PortalSpace.l) }
      }
      RowDivider()
      switch balance {
      case .loading: message("Loading…", PortalColor.muted)
      case .failed: message("Could not load. Tap Refresh to try again.", PortalColor.danger)
      case let .loaded(assets): rows(assets)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("wallet.network.\(network.id)")
  }

  @ViewBuilder private func rows(_ assets: NetworkAssets) -> some View {
    if assets.tokens.isEmpty { message("Nothing here yet", PortalColor.muted) }
    ForEach(Array(assets.tokens.enumerated()), id: \.offset) { index, token in
      if index > 0 { RowDivider() }
      KeyValueRow(label: token.symbol, value: token.amount, isCode: true)
        .accessibilityElement(children: .combine)
    }
    if assets.nftCount > 0 {
      RowDivider()
      KeyValueRow(label: "NFTs", value: "\(assets.nftCount)")
    }
  }

  private func message(_ text: String, _ color: Color) -> some View {
    Text(text).font(PortalFont.row).foregroundColor(color).padding(.horizontal, PortalSpace.l).frame(minHeight: 40)
  }
}
