//
//  ViewModelTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class ViewModelTests: XCTestCase {
  private let runner = FakeRunner()
  private let router = AppRouter()
  private let log = FakeLog()

  private func session(_ backend: FakeBackend = FakeBackend()) throws -> SessionStore {
    let store = try XCTUnwrap(UserDefaults(suiteName: "ViewModelTests"))
    store.removePersistentDomain(forName: "ViewModelTests")
    return SessionStore(
      settings: AppSettings(store: store, launch: LaunchOptions(values: [:]), firstLaunch: AppOptions()),
      connection: FakeConnection(), storage: FakeStorage(), masker: Masker(),
      config: { AppConfig(environment: $0, backupMode: $1, buildValues: [:]) },
      backend: { _ in backend }
    )
  }

  private func useCase(_ entry: CatalogEntry, state: AppState = .ready) -> UseCaseViewModel {
    UseCaseViewModel(
      entry: entry, groupTitle: "Wallet",
      networks: [
        Network(id: "eip155:1", name: "Ethereum", family: "eip155", isTestnet: false),
        Network(id: "solana:1", name: "Solana", family: "solana", isTestnet: false)
      ],
      inputs: ["network": "eip155:1"], appState: AppStateStore(state), runner: runner, router: router, log: log
    )
  }

  // MARK: - Sign in

  func testSignInGoesHome() async throws {
    let model = try SignInViewModel(session: session(), router: router, log: log)
    XCTAssertFalse(model.canSubmit)
    model.username = " ada "
    XCTAssertTrue(model.canSubmit)
    await model.signIn()
    XCTAssertEqual(router.root, .home)
  }

  func testAFailedSignInStaysAndSaysWhy() async throws {
    let model = try SignInViewModel(session: session(FakeBackend(result: .failure(DemoBackendError.refused))), router: router, log: log)
    model.username = "ada"
    await model.signUp()
    XCTAssertEqual(router.root, .signIn)
    XCTAssertEqual(model.error, DemoBackendError.refused.errorDescription)
    XCTAssertFalse(model.isWorking)
    XCTAssertEqual(log.lines.map(\.level), [.error])
  }

  func testSkipGoesHomeSignedOut() throws {
    try SignInViewModel(session: session(), router: router, log: log).skip()
    XCTAssertEqual(router.root, .home)
  }

  // MARK: - Home

  func testHomeShowsCountsOrReasons() throws {
    let spec = try ExampleSpec(bundle: .main)
    let state = AppStateStore()
    let model = try HomeViewModel(catalog: spec.catalog, appState: state, wallet: FakeWallet(), session: session(), router: router)
    func detail(_ id: String) -> String? { model.sections.flatMap(\.rows).first { $0.id == id }?.detail }

    XCTAssertEqual(detail("signing"), "Needs sign in")
    state.state = AppState(account: .demoUser)
    XCTAssertEqual(detail("signing"), "Needs a wallet")
    state.state = .ready
    XCTAssertEqual(detail("signing"), "\(spec.catalog.entries(in: "signing").count)")

    model.search = "personal"
    XCTAssertEqual(model.sections.flatMap(\.rows).map(\.id), ["signing"])
    model.search = "nothing like this"
    XCTAssertTrue(model.sections.isEmpty)
  }

  func testRefreshAsksTheWalletAndShowsWhatItSays() async throws {
    let wallet = FakeWallet()
    let model = try HomeViewModel(
      catalog: ExampleSpec(bundle: .main).catalog, appState: AppStateStore(.ready), wallet: wallet, session: session(), router: router
    )
    await model.refresh()
    XCTAssertEqual(wallet.refreshes, 1)
    wallet.wallet = WalletState(isLoaded: true, addresses: [.init(id: "eip155", name: "EVM", value: "0x1")])
    XCTAssertEqual(model.wallet.addresses.map(\.value), ["0x1"])
  }

  // MARK: - Feature group

  func testAGroupShowsTheLastResultAndTheReason() throws {
    runner.record = .sample(.failed)
    let entries = try [CatalogEntry.sample(), .sample(requires: ["clientAuthSession"])]
    let model = FeatureGroupViewModel(
      group: .init(id: "wallet", title: "Wallet"), entries: entries, appState: AppStateStore(.ready), runner: runner, router: router
    )
    XCTAssertEqual(model.rows.map(\.lastOutcome), [.failed, .failed])
    XCTAssertEqual(model.rows.map(\.lockReason), [nil, "Needs a Portal sign-in"])
    model.open(model.rows[0])
    XCTAssertEqual(router.path, [.useCase("test.case")])
  }

  // MARK: - Use case

  func testAUseCaseOpensWithoutAnOldResult() throws {
    runner.record = .sample(.passed)
    let model = try useCase(.sample())
    XCTAssertNil(model.record)
    XCTAssertFalse(model.isRunning)
  }

  func testARunShowsItsStateThenItsResult() throws {
    let model = try useCase(.sample())
    model.run()
    XCTAssertTrue(model.isRunning)
    XCTAssertEqual(runner.startedInputs, ["network": "eip155:1"])
    runner.active?.finish(.sample(.passed))
    XCTAssertFalse(model.isRunning)
    XCTAssertEqual(model.record?.outcome, .passed)

    model.run()
    XCTAssertNil(model.record, "A new run clears the last result")
  }

  func testComingBackToARunningUseCaseShowsIt() throws {
    runner.active = RunProgress(useCaseID: "test.case")
    XCTAssertTrue(try useCase(.sample()).isRunning)
  }

  func testOnlyAFlowCanBeStopped() throws {
    let single = try useCase(.sample())
    single.run()
    XCTAssertFalse(single.canStop)

    let flow = try useCase(.sample(shape: "flow"))
    XCTAssertTrue(flow.canStop)
    flow.stop()
    XCTAssertEqual(runner.active?.isStopRequested, true)
  }

  func testANetworkInputOffersItsOwnFamily() throws {
    let model = try useCase(.sample(inputs: #"[{ "name": "network", "title": "Network", "type": "network", "default": "eip155:1" }]"#))
    XCTAssertEqual(model.options(for: model.entry.inputs[0]).map(\.value), ["eip155:1"])
  }

  func testNothingIsDecidedWhileTheWalletLoads() throws {
    let model = try useCase(.sample(requires: ["wallet"]), state: AppState(account: .demoUser, isLoading: true))
    XCTAssertFalse(model.canRun)
    XCTAssertEqual(model.lockReason, "Loading the wallet")
    XCTAssertTrue(try useCase(.sample(requires: ["wallet"]), state: AppState(account: .demoUser)).canRun, "Running it reports Not run")
  }

  func testAUseCaseThatNeedsAnAccountOffersSignIn() throws {
    let model = try useCase(.sample(requires: ["signedIn"]), state: AppState())
    XCTAssertTrue(model.needsSignIn)
    router.show(.home)
    model.signIn()
    XCTAssertEqual(router.root, .signIn)
  }
}
