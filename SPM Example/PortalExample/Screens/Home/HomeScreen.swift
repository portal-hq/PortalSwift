//
//  HomeScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

struct HomeScreen: View {
  @StateObject private var model: HomeViewModel

  init(model: @autoclosure @escaping () -> HomeViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    AppScreen(title: "Portal example") {
      Button(model.isSignedIn ? "Sign out" : "Sign in") { model.signInOrOut() }
        .buttonStyle(LinkButtonStyle())
        .accessibilityIdentifier(model.isSignedIn ? "home.signOut" : "home.signIn")
    } pinned: {} content: {
      walletCard
      SearchField(prompt: "Search features", text: $model.search)
        .accessibilityIdentifier("home.search")
      ForEach(model.sections) { section in
        SectionTitle(text: section.title).padding(.top, PortalSpace.s)
        Card {
          ForEach(section.rows) { row in
            if row.id != section.rows.first?.id { RowDivider() }
            groupButton(row)
          }
        }
      }
    }
    // Also when coming back from a use case, which may have spent something.
    .onAppear { Task { await model.refresh() } }
  }

  @ViewBuilder private var walletCard: some View {
    Card {
      HStack {
        CardTitle(text: model.isSignedIn ? "Wallet" : "Not signed in")
        Spacer()
        if model.isSignedIn, !model.wallet.isOnDevice, !model.wallet.addresses.isEmpty {
          StatusBadge(tone: .attention, text: "Needs recovery")
        }
        if model.isSignedIn { refreshButton }
      }
      if !model.isSignedIn {
        cardNote("Use cases that need an account are locked.")
      } else {
        walletSummary
        RowDivider()
        HStack {
          Text(model.address?.value ?? "")
            .font(PortalFont.code)
            .foregroundColor(PortalColor.ink2)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 130, alignment: .leading)
            .accessibilityIdentifier("home.address")
          Spacer()
          Button("Open wallet") { model.openWallet() }
            .buttonStyle(LinkButtonStyle())
            .accessibilityIdentifier("home.openWallet")
        }
        .padding(.horizontal, PortalSpace.l)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("home.wallet")
  }

  @ViewBuilder private var walletSummary: some View {
    if let problem = model.state.walletProblem {
      Notice(tone: .danger, title: "Couldn't load the wallet", message: problem)
        .padding([.horizontal, .bottom], PortalSpace.l)
    } else {
      // Always these two lines, so the menu below doesn't move under a finger when the wallet has loaded.
      VStack(alignment: .leading, spacing: PortalSpace.xs) {
        Text(summary.title)
          .font(PortalFont.amount)
          .foregroundColor(PortalColor.ink)
          .lineLimit(1)
          .accessibilityIdentifier("home.balance")
        Text(summary.note).font(PortalFont.caption).foregroundColor(PortalColor.muted)
      }
      .padding([.horizontal, .bottom], PortalSpace.l)
    }
  }

  private var summary: (title: String, note: String) {
    if !model.wallet.isLoaded { return ("…", "Loading the wallet") }
    if model.wallet.addresses.isEmpty { return ("No wallet", "Open Wallet to create one") }
    return (amount, model.network.name)
  }

  private var amount: String {
    switch model.balance {
    case .loading, nil: return "…"
    case .failed: return "Not available"
    case let .loaded(assets): return assets.tokens.first.map { "\(shortened($0.amount)) \($0.symbol)" } ?? "0"
    }
  }

  /// The Wallet screen has every digit. Here they would take a second line, and move the menu.
  private func shortened(_ amount: String) -> String {
    amount.count <= 12 ? amount : amount.prefix(12) + "…"
  }

  private var refreshButton: some View {
    Button { Task { await model.refresh() } } label: {
      Group {
        if model.isRefreshing {
          ProgressView()
        } else {
          Image(systemName: "arrow.clockwise").foregroundColor(PortalColor.faint)
        }
      }
      .frame(width: PortalSize.touchTarget, height: PortalSize.touchTarget)
    }
    .disabled(model.isRefreshing)
    .accessibilityLabel("Refresh")
    .accessibilityIdentifier("home.refresh")
  }

  private func cardNote(_ text: String) -> some View {
    Text(text)
      .font(PortalFont.caption)
      .foregroundColor(PortalColor.muted)
      .padding([.horizontal, .bottom], PortalSpace.l)
  }

  private func groupButton(_ row: HomeViewModel.Row) -> some View {
    Button { model.open(row) } label: {
      NavigationRow(title: row.title, hasArrow: row.isAvailable) {
        Text(row.detail).font(PortalFont.caption).foregroundColor(PortalColor.muted)
      }
    }
    .disabled(!row.isAvailable)
    .accessibilityIdentifier("group.\(row.id)")
  }
}
