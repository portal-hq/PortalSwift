//
//  SDKOptionsTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class SDKOptionsTests: XCTestCase {
  private let on = ["Signing with presignature for personal_sign", "using the API MPC Enclave flow", "Signing with the Enclave MPC API"]
  private let off = ["Using normal sign", "using the binary MPC flow"]

  private func check(_ isOn: Bool, level: LogLevel = .debug, _ lines: [String]) async throws -> RunRecord {
    var options = AppOptions()
    options.useEnclave = isOn
    options.usePresignatures = isOn
    options.usePreGeneratedWallet = isOn
    options.logLevel = level
    return try await run(SDKOptionsInUse(options: { [options] in options }, lines: { lines }))
  }

  func testTheLogProvesEveryOption() async throws {
    let allOn = try await check(true, on)
    XCTAssertEqual(allOn.outcome, .passed, allOn.reason?.hidden ?? "")
    let allOff = try await check(false, off)
    XCTAssertEqual(allOff.outcome, .passed, allOff.reason?.hidden ?? "")
  }

  /// Signing works without presignatures too, so nothing else would show that the option did nothing.
  func testAnOptionThatDidNothingFails() async throws {
    for (lines, name) in [([off[0], on[1], on[2]], "Presignatures: on"), ([on[0], on[1]], "Enclave MPC: on")] {
      let record = try await check(true, lines)
      XCTAssertEqual(record.outcome, .failed, name)
      XCTAssertEqual(record.checks.filter { !$0.passed }.map(\.name), [name])
    }
  }

  func testAnOptionThatCannotBeTurnedOffFails() async throws {
    let record = try await check(false, off + [on[2]])
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.checks.filter { !$0.passed }.map(\.name), ["Enclave MPC: off"])
  }

  func testWithoutTheLinesThereIsNothingToCheck() async throws {
    let nothingLogged = try await check(true, [])
    XCTAssertEqual(nothingLogged.outcome, .notRun)
    let noDebugLines = try await check(true, level: .info, on)
    XCTAssertEqual(noDebugLines.outcome, .failed)
  }

  func testTheOptionsOfAJourneyAreNotSaved() throws {
    let settings = try AppSettings.fake()
    settings.set(\.useEnclave, to: true)
    settings.useForNow { $0.useEnclave = false }
    XCTAssertFalse(settings.options.useEnclave)
    settings.useForNow { $0.usePresignatures = true }
    XCTAssertTrue(settings.options.useEnclave, "Each change starts from the person's options")
    settings.set(\.logLevel, to: .debug)
    settings.useForNow(nil)
    XCTAssertTrue(settings.options.useEnclave)
    XCTAssertFalse(settings.options.usePresignatures)
    XCTAssertEqual(settings.options.logLevel, .debug, "What the person changed meanwhile stays")
  }
}
