//
//  SettingsViewModelTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class SettingsViewModelTests: XCTestCase {
  private let router = AppRouter()
  private let runner = FakeRunner()
  private let state = AppStateStore()

  private func model(_ settings: AppSettings) throws -> SettingsViewModel {
    let session = SessionStore(
      settings: settings, connection: FakeConnection(), storage: FakeStorage(), portalAuth: FakeClientAuth(), masker: Masker(), log: FakeLog(),
      config: { AppConfig(environment: $0, backupMode: $1, buildValues: [:]) }, backend: { _ in FakeBackend() }
    )
    return SettingsViewModel(
      settings: settings, session: session, appState: state, runner: runner, router: router, build: ConfigSnapshot.sample.build
    )
  }

  func testASwitchChangesItsOption() throws {
    let settings = try AppSettings.fake()
    let model = try model(settings)
    model.portalOption(\.useEnclave).wrappedValue = true
    model.portalOption(\.googleDriveFolder).wrappedValue = .visible
    XCTAssertTrue(settings.options.useEnclave)
    XCTAssertEqual(settings.options.googleDriveFolder, .visible)
    XCTAssertNil(model.problem)
  }

  func testNothingChangesWhileAUseCaseRuns() throws {
    let settings = try AppSettings.fake()
    let model = try model(settings)
    runner.isBusy = true
    model.portalOption(\.useEnclave).wrappedValue = true
    XCTAssertFalse(settings.options.useEnclave)
    XCTAssertNotNil(model.problem)
    runner.isBusy = false
    model.portalOption(\.useEnclave).wrappedValue = true
    XCTAssertTrue(settings.options.useEnclave)
    XCTAssertNil(model.problem)
  }

  func testTheAccountKindIsTheSignedInOneOrTheNextOne() throws {
    let settings = try AppSettings.fake()
    settings.set(\.isAccountAbstracted, to: true)
    let model = try model(settings)
    XCTAssertTrue(model.isAccountAbstracted)
    state.state = .ready
    XCTAssertFalse(model.isAccountAbstracted)
  }

  func testDeleteKeychainOpensItsUseCase() throws {
    try model(.fake()).deleteKeychain()
    XCTAssertEqual(router.path, [.useCase("wallet.deleteKeychain")])
  }
}
