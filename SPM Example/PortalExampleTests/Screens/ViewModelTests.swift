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
  private var asksBeforeSpending = true
  private let runner = FakeRunner()
  private let router = AppRouter()
  private let log = FakeLog()

  private func useCase(_ entry: CatalogEntry, state: AppState = .ready) -> UseCaseViewModel {
    UseCaseViewModel(
      entry: entry, groupTitle: "Wallet",
      networks: [.monad, .base, .solana],
      inputs: ["network": "eip155:10143"], appState: AppStateStore(state), runner: runner, router: router, log: log,
      balances: BalanceStore(assets: FakeTransfers(), log: log), asksBeforeSpending: { self.asksBeforeSpending }
    )
  }

  // MARK: - Sign in

  func testSignInGoesHome() async throws {
    let model = try SignInViewModel(session: .fake(), router: router, log: log)
    XCTAssertFalse(model.canSubmit)
    model.username = " ada "
    XCTAssertTrue(model.canSubmit)
    await model.signIn()
    XCTAssertEqual(router.root, .home)
  }

  func testAFailedSignInStaysAndSaysWhy() async throws {
    let model = try SignInViewModel(session: .fake(FakeBackend(result: .failure(DemoBackendError.refused))), router: router, log: log)
    model.username = "ada"
    await model.signUp(isAccountAbstracted: false)
    XCTAssertEqual(router.root, .signIn)
    XCTAssertEqual(model.error, DemoBackendError.refused.errorDescription)
    XCTAssertFalse(model.isWorking)
    XCTAssertEqual(log.lines.map(\.level), [.error])
  }

  func testSignInWithPortalHasItsOwnScreen() throws {
    try SignInViewModel(session: .fake(), router: router, log: log).signInWithPortal()
    XCTAssertEqual(router.path, [.clientAuth])
  }

  func testSkipGoesHomeSignedOut() throws {
    try SignInViewModel(session: .fake(), router: router, log: log).skip()
    XCTAssertEqual(router.root, .home)
  }

  // MARK: - Feature group

  func testAGroupShowsTheLastResultAndTheReason() throws {
    runner.record = .sample(.failed)
    let entries = try [CatalogEntry.sample(), .sample(requires: ["clientAuthSession"])]
    let model = FeatureGroupViewModel(
      group: .init(id: "wallet", title: "Wallet", screen: nil), entries: entries, appState: AppStateStore(.ready), runner: runner, router: router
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
    XCTAssertEqual(runner.startedInputs, ["network": "eip155:10143"])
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

  func testATransactionLeadsToItsPageOnTheExplorer() throws {
    let model = try useCase(.sample())
    XCTAssertNil(model.transactionPage)
    model.run()
    runner.active?.finish(.sample(.passed, json: #"{ "txHash": "0xab", "chainId": "eip155:10143" }"#))
    XCTAssertEqual(model.transactionPage?.absoluteString, "https://scan.example/0xab")
  }

  func testANetworkInputOffersItsOwnFamily() throws {
    let input = #"[{ "name": "network", "title": "Network", "type": "network", "default": "eip155:10143" }]"#
    let read = try useCase(.sample(inputs: input))
    XCTAssertEqual(read.options(for: read.entry.inputs[0]).map(\.title), ["Monad testnet", "Base"])
    let testnet = try useCase(.sample(risk: "testnet", inputs: input))
    XCTAssertEqual(testnet.options(for: testnet.entry.inputs[0]).map(\.title), ["Monad testnet"])
  }

  func testAPasswordIsAskedForOnlyWhenTheRunCanStart() throws {
    let secret = #"[{ "name": "password", "title": "Password", "type": "secret" }]"#
    let locked = try useCase(.sample(requires: ["clientAuthSession"], inputs: secret))
    locked.run()
    XCTAssertNil(locked.missingSecret, "It ends as Not run")
    XCTAssertNotNil(runner.startedInputs)

    runner.active = nil
    let model = try useCase(.sample(inputs: secret))
    model.run()
    let input = try XCTUnwrap(model.missingSecret)
    XCTAssertFalse(model.isRunning)
    model.run(with: "correct horse", for: input)
    XCTAssertNil(model.missingSecret)
    XCTAssertEqual(runner.startedInputs?["password"], "correct horse")
  }

  func testRealMoneyIsSpentOnlyAfterAnOK() async throws {
    let input = #"[{ "name": "network", "title": "Network", "type": "network", "default": "eip155:10143" }]"#
    let model = try useCase(.sample(risk: "mainnet", inputs: input))
    model.run()
    let spending = try XCTUnwrap(model.spending)
    XCTAssertEqual(spending.details.map(\.value), ["Monad testnet"])
    XCTAssertNil(runner.startedInputs)
    XCTAssertFalse(model.isRunning)

    model.spend()
    XCTAssertNotNil(runner.startedInputs)
  }

  func testRealMoneyIsNotAskedAboutWhenTheSwitchIsOffOrNothingCanRun() throws {
    let locked = try useCase(.sample(risk: "mainnet", requires: ["clientAuthSession"]))
    locked.run()
    XCTAssertNil(locked.spending, "It ends as Not run")

    runner.active = nil
    asksBeforeSpending = false
    let model = try useCase(.sample(risk: "mainnet"))
    model.run()
    XCTAssertNil(model.spending)
    XCTAssertTrue(model.isRunning)
  }

  func testABuilderFillsInAPresetAndAsksOnlyBeforeItSigns() async throws {
    let reviews = ActionReviews { true }
    let useCase = try useCase(.sample(risk: "mainnet", screen: "builder"))
    let model = ActionBuilderViewModel(useCase: useCase, reviews: reviews) { inputs in
      [ActionPreset("Close on \(inputs["network"] ?? "")", action: "close", args: ["marketId": "m1"])]
    }
    await model.load()
    XCTAssertEqual(model.options.map(\.title), ["Close on eip155:10143"])
    model.choice = "0"
    XCTAssertEqual(useCase.inputs, ["network": "eip155:10143", "action": "close", "args": "{\n  \"marketId\" : \"m1\"\n}"])

    useCase.run()
    XCTAssertNil(useCase.spending, "It is asked later, with what will be signed")
    XCTAssertNotNil(runner.startedInputs)

    async let approval: Void = reviews.approve(ActionReview(title: "close", details: [("Market", "BTC")]))
    let review = await model.$review.values.first { $0 != nil } ?? nil
    XCTAssertEqual(review?.action, "close")
    XCTAssertEqual(review?.details.map(\.value), ["BTC"])
    model.sign()
    try await approval
    XCTAssertNil(model.review)
  }

  func testABuilderSaysWhyItHasNoPresets() async throws {
    let model = try ActionBuilderViewModel(useCase: useCase(.sample(screen: "builder")), reviews: ActionReviews { true }) { _ in
      throw DemoBackendError.refused
    }
    await model.load()
    XCTAssertEqual(model.problem, DemoBackendError.refused.errorDescription)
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
