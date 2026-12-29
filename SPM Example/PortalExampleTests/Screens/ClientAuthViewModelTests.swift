//
//  ClientAuthViewModelTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class ClientAuthViewModelTests: XCTestCase {
  private let runner = FakeRunner()
  private let router = AppRouter()
  private let flow = ClientAuthFlow()
  private let appState = AppStateStore(AppState())

  private func screen() throws -> ClientAuthViewModel {
    let catalog = try ExampleSpec(bundle: .main).catalog
    let group = try XCTUnwrap(catalog.group("clientAuth"))
    let entries = catalog.entries(in: group.id)
    return ClientAuthViewModel(
      list: FeatureGroupViewModel(group: group, entries: entries, appState: appState, runner: runner, router: router),
      entries: entries, flow: flow, appState: appState, runner: runner, router: router
    )
  }

  func testEachButtonRunsAUseCaseWithWhatIsOnTheScreen() throws {
    let model = try screen()
    model.email = "ada@example.com"
    model.sendMagicLink()
    XCTAssertEqual(model.useCaseID, "clientAuth.sendMagicLink")
    XCTAssertEqual(runner.startedInputs, ["email": "ada@example.com"])
    XCTAssertTrue(model.isRunning)

    runner.active?.finish(.sample(.passed))
    XCTAssertFalse(model.isRunning)
    model.usesExternalBrowser = true
    model.signInWithApple()
    XCTAssertEqual(model.useCaseID, "clientAuth.apple")
    XCTAssertEqual(runner.startedInputs, ["browser": "External browser"])
  }

  func testTheSetupLinkOfASignInFillsTheScreen() throws {
    let model = try screen()
    XCTAssertFalse(model.needsCode)
    XCTAssertNil(model.qrLink, "The example secret alone is no setup link")
    flow.needCode(.init(userJwt: "jwt", setupLink: FakeClientAuth.setupLink))
    XCTAssertTrue(model.needsCode)
    XCTAssertEqual(model.secret, FakeClientAuth.setupLink)
    XCTAssertEqual(model.qrLink, FakeClientAuth.setupLink)
  }

  func testTheScreenSaysWhyNobodyCanSignIn() throws {
    XCTAssertNil(try screen().problem)
    appState.state = AppState(isClientAuthSetUp: false)
    XCTAssertEqual(try screen().problem, "Portal sign-in isn't set up")
  }

  func testComingBackShowsTheSignInThatIsGoingOn() throws {
    runner.active = RunProgress(useCaseID: "clientAuth.google")
    let model = try screen()
    XCTAssertTrue(model.isRunning)
    XCTAssertEqual(model.useCaseID, "clientAuth.google")
    model.stop()
    XCTAssertEqual(runner.active?.isStopRequested, true)
  }

  func testASignedInUserGoesBackToTheApp() throws {
    appState.state = AppState(account: .clientAuth)
    let model = try screen()
    XCTAssertTrue(model.isSignedIn)
    model.finish()
    XCTAssertEqual(router.root, .home)
  }
}
