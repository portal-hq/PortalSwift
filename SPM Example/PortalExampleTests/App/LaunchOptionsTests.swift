//
//  LaunchOptionsTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class LaunchOptionsTests: XCTestCase {
  func testEachOptionChangesItsSetting() {
    let launch = LaunchOptions(values: [
      "pe.environment": "staging", "pe.backupMode": "self", "pe.accountAbstraction": "on", "pe.enclave": "on",
      "pe.presignatures": "on", "pe.preGeneratedWallet": "off", "pe.logLevel": "debug",
      "pe.confirmRealFunds": "off", "pe.askBeforeSigning": "on", "pe.signOut": "on", "pe.open": "signing.personalSign"
    ])
    let expected = AppOptions(
      environment: .staging, backupMode: .selfManaged, isAccountAbstracted: true, useEnclave: true,
      usePresignatures: true, usePreGeneratedWallet: false, logLevel: .debug, confirmRealFunds: false, askBeforeSigning: true
    )
    XCTAssertEqual(launch.applied(to: AppOptions()), expected)
    XCTAssertTrue(launch.shouldSignOut)
    XCTAssertEqual(launch.screenToOpen, "signing.personalSign")
  }

  func testInputsCanBeSetForTheUseCaseThatOpens() {
    let launch = LaunchOptions(values: ["pe.open": "send.asset", "pe.inputs": "to=0x1&token=USDC&note=a%20b%26c"])
    XCTAssertEqual(launch.inputs, ["to": "0x1", "token": "USDC", "note": "a b&c"])
    XCTAssertEqual(LaunchOptions(values: [:]).inputs, [:])
  }

  func testAMissingOrWrongValueChangesNothing() {
    XCTAssertEqual(LaunchOptions(values: [:]).applied(to: AppOptions()), AppOptions())
    let wrong = LaunchOptions(values: ["pe.environment": "moon", "pe.enclave": "yes"])
    XCTAssertEqual(wrong.applied(to: AppOptions()), AppOptions())
    XCTAssertFalse(wrong.shouldSignOut)
  }

  func testOptionsSavedByAnOlderBuildAreKept() throws {
    let saved = Data(#"{ "environment": "staging", "useEnclave": true, "logLevel": "from the future" }"#.utf8)
    let options = try JSONDecoder().decode(AppOptions.self, from: saved)
    XCTAssertEqual(options, AppOptions(environment: .staging, useEnclave: true))
  }

  func testALaunchOptionIsNotSaved() throws {
    let store = try XCTUnwrap(UserDefaults(suiteName: "LaunchOptionsTests"))
    defer { store.removePersistentDomain(forName: "LaunchOptionsTests") }
    let launch = LaunchOptions(values: ["pe.enclave": "on"])

    let settings = AppSettings(store: store, launch: launch, firstLaunch: AppOptions())
    XCTAssertTrue(settings.options.useEnclave)
    settings.set(\.environment, to: .staging)

    let nextLaunch = AppSettings(store: store, launch: LaunchOptions(values: [:]), firstLaunch: AppOptions())
    XCTAssertFalse(nextLaunch.options.useEnclave)
    XCTAssertEqual(nextLaunch.options.environment, .staging)
  }
}
