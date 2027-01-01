//
//  HomeViewModelTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class HomeViewModelTests: XCTestCase {
  private let router = AppRouter()
  private let state = AppStateStore()
  private let wallet = FakeWallet()
  private lazy var balances = BalanceStore(
    assets: FakeAssets(assets: [Network.monad.id: .init(tokens: [.init(symbol: "MON", amount: "0.42")], nftCount: 0)]), log: FakeLog()
  )

  private func model() throws -> HomeViewModel {
    try HomeViewModel(
      catalog: ExampleSpec(bundle: .main).catalog, network: .monad, appState: state, wallet: wallet, balances: balances,
      session: .fake(), router: router
    )
  }

  func testAGroupShowsItsCountOrWhyItIsLocked() throws {
    let model = try model()
    func detail(_ id: String) -> String? { model.sections.flatMap(\.rows).first { $0.id == id }?.detail }

    XCTAssertEqual(detail("signing"), "Needs sign in")
    state.state = AppState(account: .demoUser)
    XCTAssertEqual(detail("signing"), "Needs a wallet")
    state.state = .ready
    let count = try ExampleSpec(bundle: .main).catalog.entries(in: "signing").count
    XCTAssertEqual(detail("signing"), "\(count)")
  }

  func testSearchFindsAGroupByWhatIsInIt() throws {
    let model = try model()
    model.search = "typed data"
    XCTAssertEqual(model.sections.flatMap(\.rows).map(\.id), ["signing"])
    model.search = "nothing like this"
    XCTAssertTrue(model.sections.isEmpty)
  }

  func testSignedOutWhatStillWorksComesFirst() throws {
    let model = try model()
    XCTAssertEqual(model.sections.first?.title, "Open without sign in")
    XCTAssertEqual(model.sections.first?.rows.map(\.id), ["clientAuth", "qa", "sanity", "logs", "settings"])
    XCTAssertEqual(model.sections.flatMap(\.rows).filter { $0.id == "logs" }.count, 1)
    state.state = .ready
    XCTAssertEqual(model.sections.map(\.title), ["Core", "Smart accounts", "Integrations", "Tools"])
  }

  func testSignedOutEveryLockedGroupNeedsSignIn() throws {
    let locked = try model().sections.flatMap(\.rows).filter { !$0.isOpen }
    XCTAssertEqual(Set(locked.map(\.detail)), ["Needs sign in"])
  }

  func testARowOpensItsGroupOrItsScreen() throws {
    state.state = .ready
    let model = try model()
    for row in model.sections.flatMap(\.rows) where ["signing", "settings", "logs"].contains(row.id) {
      model.open(row)
    }
    XCTAssertEqual(router.path, [.group("signing"), .settings])
    XCTAssertTrue(router.isShowingLogs)
  }

  func testRefreshReadsTheWalletAndItsBalance() async throws {
    let model = try model()
    await model.refresh()
    XCTAssertEqual(wallet.refreshes, 0, "Nobody is signed in")

    state.state = .ready
    wallet.wallet = .ready
    await model.refresh()
    XCTAssertEqual(wallet.refreshes, 1)
    XCTAssertEqual(model.address?.value, "0x1")
    XCTAssertEqual(model.balance, .loaded(.init(tokens: [.init(symbol: "MON", amount: "0.42")], nftCount: 0)))
  }
}
