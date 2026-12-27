//
//  WalletViewModelTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

@MainActor
final class WalletViewModelTests: XCTestCase {
  private let router = AppRouter()
  private let wallet = FakeWallet()
  private let log = FakeLog()
  private let monad = NetworkAssets(tokens: [.init(symbol: "MON", amount: "0.42")], nftCount: 2)
  private lazy var balances = BalanceStore(assets: FakeAssets(assets: [Network.monad.id: monad]), log: log)

  private func model() throws -> WalletViewModel {
    try WalletViewModel(
      networks: [.monad, .base, .solana], appState: AppStateStore(.ready), wallet: wallet, balances: balances,
      session: .fake(), router: router
    )
  }

  func testItShowsEachNetworkTheWalletHasAnAddressOn() async throws {
    let model = try model()
    XCTAssertTrue(model.rows.isEmpty)
    wallet.wallet = .ready
    XCTAssertEqual(model.rows.map(\.id), [Network.monad.id, Network.base.id])
    XCTAssertEqual(model.rows.map(\.balance), [.loading, .loading])
  }

  func testANetworkThatFailsDoesNotBlockTheOthers() async throws {
    let model = try model()
    wallet.wallet = .ready
    await model.refresh()
    XCTAssertEqual(model.rows.map(\.balance), [.loaded(monad), .failed])
    XCTAssertEqual(log.texts.count, 1)
    XCTAssertTrue(log.texts[0].contains("Base"), log.texts[0])
    XCTAssertFalse(model.isRefreshing)
  }

  func testABalanceNeverReachesTheNextUser() async {
    let loading = Task { await balances.load([.monad]) }
    await Task.yield()
    balances.clear()
    await loading.value
    XCTAssertTrue(balances.balances.isEmpty)
  }

  func testButtonsOpenTheirUseCase() throws {
    let model = try model()
    model.create()
    model.fund()
    XCTAssertEqual(router.path, [.useCase("wallet.create"), .useCase("send.receiveTestnet")])
    model.signOut()
    XCTAssertEqual(router.root, .signIn)
  }

  func testTheNativeCoinComesFirst() throws {
    let json = #"{ "nativeBalance": { "balance": "1", "symbol": "ETH" }, "tokenBalances": [{ "balance": "2", "symbol": "USDC" }], "nfts": [{}] }"#
    let assets = try NetworkAssets(JSONDecoder().decode(AssetsResponse.self, from: Data(json.utf8)))
    XCTAssertEqual(assets.tokens.map(\.symbol), ["ETH", "USDC"])
    XCTAssertEqual(assets.nftCount, 1)
  }
}
