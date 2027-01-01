//
//  ClientAuthTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

@MainActor
final class ClientAuthTests: XCTestCase {
  private let calls = Calls()
  private let flow = ClientAuthFlow()
  private lazy var auth = FakeClientAuth(calls: calls)
  private lazy var accounts = FakeSignIns(calls: calls)
  private var pages: [URL] = []
  private let signedOut = AppState(account: .none, isClientAuthSetUp: true)
  private let link = ["redirectUrl": FakeClientAuth.magicLink]

  private func useCase(_ id: String) throws -> UseCase {
    let all = clientAuthUseCases(
      auth: auth, flow: flow, accounts: accounts, wallet: FakeWalletCalls(calls: calls),
      redirectURL: { FakeClientAuth.redirectURL },
      openBrowser: { [weak self] in self?.pages.append($0); return true }
    )
    return try XCTUnwrap(all.first { $0.id == id })
  }

  private func run(_ id: String, _ inputs: [String: String] = [:], in state: AppState? = nil) async throws -> RunRecord {
    try await run(useCase(id), inputs: inputs, in: state ?? signedOut)
  }

  /// Answers the next question, once it is asked.
  private func answer(_ isYes: Bool) -> Task<ClientAuthFlow.Question?, Never> {
    Task {
      for await question in flow.$question.values {
        guard let question else { continue }
        flow.answer(isYes)
        return question
      }
      return nil
    }
  }

  // MARK: - Magic link

  func testALinkSignsInOnlyAfterThePersonSaysItIsTheirs() async throws {
    let question = answer(true)
    let record = try await run("clientAuth.confirmMagicLink", link)

    let title = await question.value?.title
    XCTAssertEqual(title, "Sign in as ada@example.com?")
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(calls.names, ["whose link", "confirm", "sign in"])
  }

  /// Someone else can send a link that signs in to their account.
  func testALinkOfSomeoneElseIsNeverConfirmed() async throws {
    _ = answer(false)
    let record = try await run("clientAuth.confirmMagicLink", link)

    XCTAssertEqual(record.outcome, .stopped)
    XCTAssertEqual(calls.names, ["whose link"])
    XCTAssertNil(flow.pendingLink)
  }

  func testAConfirmedLinkIsNotAskedAboutAgain() async throws {
    _ = answer(true)
    _ = try await run("clientAuth.confirmMagicLink", link)
    let again = try await run("clientAuth.confirmMagicLink", link)

    XCTAssertEqual(again.outcome, .passed)
    XCTAssertEqual(calls.names, ["whose link", "confirm", "sign in", "confirm", "sign in"])
  }

  func testARefusedLinkIsForgottenAndAnotherErrorKeepsIt() async throws {
    auth.problem = PortalAuthError.rateLimited
    _ = answer(true)
    _ = try await run("clientAuth.confirmMagicLink", link)
    XCTAssertNotNil(flow.pendingLink, "The same link can be tried again")

    auth.problem = PortalAuthError.grantRejected
    _ = answer(true)
    let record = try await run("clientAuth.confirmMagicLink", link)
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertNil(flow.pendingLink)
  }

  func testAnotherLinkIsNotASignIn() async throws {
    let record = try await run("clientAuth.completeRedirect", ["redirectUrl": "https://example.com"])
    XCTAssertEqual(record.reason?.hidden, "This isn't a sign-in link of this app")
  }

  // MARK: - Google and Apple

  func testClosingTheSignInPageIsNotAFailure() async throws {
    auth.problem = PortalAuthSignInError.closed
    let record = try await run("clientAuth.google")
    XCTAssertEqual(record.outcome, .stopped)
  }

  func testTheExternalBrowserComesBackWithALink() async throws {
    Task {
      while !flow.receive(FakeClientAuth.googleRedirect) {
        await Task.yield()
      }
    }
    let record = try await run("clientAuth.google", ["browser": "External browser"])

    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(pages.count, 1)
    XCTAssertEqual(calls.names, ["page of Google", "complete", "sign in"])
  }

  func testStopEndsTheWaitForALinkAtOnce() async throws {
    let spec = try ExampleSpec(bundle: .main)
    let entry = try XCTUnwrap(spec.catalog.entry("clientAuth.completeRedirect"))
    let runner = try UseCaseRunner(
      useCases: [useCase(entry.id)], journal: .temporary, masker: Masker(), log: FakeLog(), appState: { self.signedOut }, config: { .sample }
    )
    let run = runner.start(entry, inputs: [:])
    for await steps in run.$steps.values where !steps.isEmpty {
      break
    }
    run.stopAfterThisStep()
    let record = try await run.end()
    XCTAssertEqual(record.outcome, .stopped)
  }

  // MARK: - The code

  func testASignInWithTwoStepsEndsWithACode() async throws {
    auth.result = .totpRequired(.init(userJwt: "jwt", totpLink: FakeClientAuth.setupLink, endUserId: "user-1"))
    let first = try await run("clientAuth.google")
    XCTAssertEqual(first.outcome, .passed)
    XCTAssertEqual(flow.codeStep, .init(userJwt: "jwt", setupLink: FakeClientAuth.setupLink))

    // Without a code the app makes one from the setup link.
    let second = try await run("clientAuth.totp.verify")
    XCTAssertEqual(second.outcome, .passed, second.reason?.hidden ?? "")
    XCTAssertEqual(calls.names, ["Google", "verify 6 digits for jwt", "sign in"])
    XCTAssertNil(flow.codeStep)
  }

  func testACodeIsOfNoUseWithoutASignIn() async throws {
    let record = try await run("clientAuth.totp.verify", ["code": "123456"])
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(calls.names, [])
  }

  /// The first test value of RFC 6238, for SHA-1 and six digits.
  func testTheCodeGeneratorFollowsTheStandard() throws {
    let secret = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
    XCTAssertEqual(try generateTotpCode(secret, nowMs: 59000).code, "287082")
  }

  // MARK: - After the sign-in

  func testANewUserIsRegisteredAndGetsAWallet() async throws {
    accounts.account = PortalAccount(clientID: "client", isAccountAbstracted: false, ethereum: "", needsRegistration: true)
    let record = try await run("clientAuth.google")
    XCTAssertEqual(record.outcome, .passed, record.reason?.hidden ?? "")
    XCTAssertEqual(calls.names, ["Google", "sign in", "register", "create"])
  }

  func testNoWalletIsMadeWhenTheSettingsOfTheEnvironmentSaySo() async throws {
    accounts.account = PortalAccount(clientID: "client", isAccountAbstracted: false, ethereum: "", needsRegistration: false)
    auth.autoCreateWallet = false
    _ = try await run("clientAuth.google")
    XCTAssertEqual(calls.names, ["Google", "sign in"])
  }

  /// The person is signed in, but can't make a self-managed backup, and the result has to say so.
  func testAFailedRegistrationFailsTheRunAndStaysSignedIn() async throws {
    accounts.account = PortalAccount(clientID: "client", isAccountAbstracted: false, ethereum: "0x1", needsRegistration: true)
    accounts.registrationProblem = DemoBackendError.refused
    let record = try await run("clientAuth.google")
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertTrue(accounts.isPortalUser)
  }

  // MARK: - Checks of the SDK

  func testARedirectThatNobodyAskedForHasToBeRefused() async throws {
    auth.problem = PortalAuthError.oauthFlowNotStarted
    let bySDK = try await run("clientAuth.unsolicitedRedirect")
    XCTAssertEqual(bySDK.outcome, .passed, bySDK.reason?.hidden ?? "")

    auth.problem = nil
    let accepted = try await run("clientAuth.unsolicitedRedirect")
    XCTAssertEqual(accepted.outcome, .failed)

    auth.problem = URLError(.notConnectedToInternet)
    let offline = try await run("clientAuth.unsolicitedRedirect")
    XCTAssertEqual(offline.outcome, .blocked, "Without a network this says nothing about the SDK")
  }

  func testTheSavedSessionHasToMatchTheSignIn() async throws {
    let nobody = try await run("clientAuth.restoreSession")
    XCTAssertEqual(nobody.outcome, .passed)

    auth.saved = FakeSession()
    let leftOver = try await run("clientAuth.restoreSession")
    XCTAssertEqual(leftOver.outcome, .failed, "A session is left although nobody is signed in with Portal")

    accounts.isPortalUser = true
    let signedIn = try await run("clientAuth.restoreSession")
    XCTAssertEqual(signedIn.outcome, .passed)
  }

  func testSigningOutLeavesNoSession() async throws {
    auth.saved = FakeSession()
    let record = try await run("clientAuth.clearSession", in: AppState(account: .clientAuth, isClientAuthSetUp: true))
    XCTAssertEqual(calls.names, ["sign out"])
    XCTAssertEqual(record.outcome, .failed, "The fake keeps its session, and the use case has to see that")
  }

  func testNobodySignsInOnTopOfAnotherUser() async throws {
    let record = try await run("clientAuth.google", in: AppState(account: .demoUser, isClientAuthSetUp: true))
    XCTAssertEqual(record.outcome, .notRun)
    XCTAssertEqual(record.reason?.hidden, "Sign out first")
  }
}
