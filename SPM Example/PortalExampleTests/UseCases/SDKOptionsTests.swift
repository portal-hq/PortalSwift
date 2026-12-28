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
  private let on = ["[Portal] Signing with presignature", "using the API MPC Enclave flow"]
  private let off = ["Using normal sign", "using the binary MPC flow"]

  private func check(presignatures: Bool, preGenerated: Bool, level: LogLevel = .debug, _ lines: [String]) async throws -> RunRecord {
    var options = AppOptions()
    options.usePresignatures = presignatures
    options.usePreGeneratedWallet = preGenerated
    options.logLevel = level
    return try await run(SDKOptionsInUse(options: { [options] in options }, lines: { lines }))
  }

  func testTheLogProvesBothOptions() async throws {
    let allOn = try await check(presignatures: true, preGenerated: true, on)
    XCTAssertEqual(allOn.outcome, .passed, allOn.reason?.hidden ?? "")
    let allOff = try await check(presignatures: false, preGenerated: false, off)
    XCTAssertEqual(allOff.outcome, .passed, allOff.reason?.hidden ?? "")
  }

  /// Signing works without presignatures too, so nothing else would show that the option did nothing.
  func testAnOptionThatDidNothingFails() async throws {
    let record = try await check(presignatures: true, preGenerated: true, [off[0], on[1]])
    XCTAssertEqual(record.outcome, .failed)
    XCTAssertEqual(record.checks.filter { !$0.passed }.map(\.name), ["Presignatures: on"])
  }

  func testWithoutTheLinesThereIsNothingToCheck() async throws {
    let nothingLogged = try await check(presignatures: true, preGenerated: true, [])
    XCTAssertEqual(nothingLogged.outcome, .notRun)
    let noDebugLines = try await check(presignatures: true, preGenerated: true, level: .info, on)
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
