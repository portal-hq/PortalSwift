//
//  StructureTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import UIKit
import XCTest

final class StructureTests: XCTestCase {
  private func swiftFiles(in folder: String) -> [URL] {
    let root = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../\(folder)").standardized
    let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    return files.filter { $0.pathExtension == "swift" }
  }

  func testEveryFileSaysWhoCreatedIt() throws {
    for file in swiftFiles(in: "PortalExample") + swiftFiles(in: "PortalExampleTests") {
      let header = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").prefix(6)
      XCTAssertEqual(header.dropFirst().first, "//  \(file.lastPathComponent)")
      XCTAssertTrue(header.contains { $0.hasPrefix("//  Created by ") }, file.lastPathComponent)
    }
  }

  /// The README is the way into the code, so a file it names must be there.
  func testTheReadmeNamesFilesThatExist() throws {
    let app = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../PortalExample").standardized
    let repository = app.appendingPathComponent("../..").standardized
    let words = try String(contentsOf: app.appendingPathComponent("README.md"), encoding: .utf8).components(separatedBy: "`")
    let files = words.filter { $0.range(of: #"^[\w/.-]+\.(swift|json|py|yaml)$"#, options: .regularExpression) != nil }
    XCTAssertGreaterThan(files.count, 10)
    for file in files {
      let isThere = [app, repository].contains { FileManager.default.fileExists(atPath: $0.appendingPathComponent(file).path) }
      XCTAssertTrue(isThere, file)
    }
  }

  /// A missing font falls back to the system one without any error.
  func testEveryFontIsInTheApp() {
    for name in PortalFont.names {
      XCTAssertEqual(UIFont(name: name, size: 12)?.fontName, name)
    }
  }

  /// `PortalSDK/` is the only folder that talks to `Portal`. `Auth/ClientAuth/` signs users in
  /// with the SDK, and hands over a session instead of calling `Portal` for a feature.
  func testOnlyTheSDKFolderCallsPortal() throws {
    let others = swiftFiles(in: "PortalExample").filter {
      !$0.path.contains("/PortalSDK/") && !$0.path.contains("/Auth/ClientAuth/")
    }
    XCTAssertGreaterThan(others.count, 20)
    for file in others {
      let code = try String(contentsOf: file, encoding: .utf8)
      XCTAssertNil(code.range(of: #"\bPortal(\(|\.[a-z])|\.portal\(\)|(?<![-\w])portal\.[a-z]"#, options: .regularExpression), file.lastPathComponent)
    }
  }
}
