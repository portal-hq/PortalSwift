//
//  LogExportTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

final class LogExportTests: XCTestCase {
  private let masker = Masker()

  private func entry(_ id: Int, _ level: LogLevel, _ source: LogEntry.Source, _ message: String) -> LogEntry {
    LogEntry(id: id, date: Date(timeIntervalSince1970: 0.5), level: level, source: source, message: masker.mask(message), run: nil)
  }

  private var entries: [LogEntry] {
    [
      entry(1, .info, .app, "Signed in. username: ada-lovelace"),
      entry(2, .debug, .sdk, "POST Authorization: Bearer key-1234567"),
      entry(3, .debug, .useCase, "Input to: 0x1")
    ]
  }

  private func text(sensitive: Bool, debug: Bool) -> String {
    LogExport(entries: entries, visibility: .init(showsSensitive: sensitive, showsSDKDebug: debug), config: .sample).text
  }

  func testAFileHoldsWhatTheSwitchesShow() {
    let safe = text(sensitive: false, debug: false)
    XCTAssertTrue(safe.contains("1970-01-01T00:00:00.500Z  INFO  App  Signed in. username: ••••••••"))
    XCTAssertFalse(safe.contains("POST"), "SDK debug lines are left out")
    XCTAssertTrue(safe.contains("Input to: 0x1"), "The app's own debug lines stay")
    XCTAssertTrue(safe.contains("Sensitive data: Hidden\nSDK debug lines: Left out"))
    XCTAssertTrue(safe.contains("User: ••••••••"))

    XCTAssertTrue(text(sensitive: false, debug: true).contains("Bearer ••••••••"))
    XCTAssertTrue(text(sensitive: true, debug: true).contains("Bearer key-1234567"))
  }

  func testTheFileNameWarnsAboutSensitiveData() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let safe = try LogExport(entries: entries, visibility: .init(), config: .sample).write(to: folder)
    XCTAssertFalse(safe.url.lastPathComponent.contains("sensitive"))
    let open = try LogExport(entries: entries, visibility: .init(showsSensitive: true), config: .sample).write(to: folder)
    XCTAssertTrue(open.url.lastPathComponent.contains("sensitive"))
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1, "The last file is removed")
  }
}
