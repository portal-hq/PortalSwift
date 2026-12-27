//
//  Checks.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// A check the catalog asks for. The type stays a string so that an unknown one fails the run it
/// belongs to, with its name, instead of stopping the app from reading the catalog.
struct CheckSpec: Decodable {
  let type: String
  let path: PerPlatform<String>?
  let value: String?
}

struct CheckResult: Codable, Equatable {
  let name: String
  let passed: Bool
  let detail: String
}

/// The catalog asks for something that can't be checked. This is a mistake in the catalog, and it
/// fails the run.
struct InvalidCheck: LocalizedError {
  let reason: String
  var errorDescription: String? { "Invalid check: \(reason)" }
}

extension CheckSpec {
  private enum Kind: String { case notEmpty, equals, matches, contains, sameAddress }

  func evaluate(_ result: ResultTree) throws -> CheckResult {
    guard let kind = Kind(rawValue: type) else { throw InvalidCheck(reason: "unknown type \(type)") }
    let path = path?.ios ?? ""
    guard let actual = result[path] else { throw InvalidCheck(reason: "the result has no field \(path)") }

    switch kind {
    case .notEmpty:
      return CheckResult(name: "\(path.asLabel) is not empty", passed: !actual.isEmpty, detail: actual.isEmpty ? "It is empty" : "")
    case .equals:
      let expected = try expectedValue()
      return CheckResult(name: "\(path.asLabel) is \(expected)", passed: actual.leafText == expected, detail: "Got \(actual.leafText ?? actual.json)")
    case .matches:
      let text = actual.leafText ?? ""
      let passed = try text.range(of: expectedValue(), options: .regularExpression) != nil
      return CheckResult(name: "\(path.asLabel) has the right format", passed: passed, detail: "Got \(text)")
    case .contains:
      let expected = try expectedValue()
      return CheckResult(name: "\(path.asLabel) contains \(expected)", passed: actual.json.contains(expected), detail: "")
    case .sameAddress:
      // Its value names another field of the result. EVM addresses can differ in upper and lower case.
      let other = try expectedValue()
      guard let expected = result[other]?.leafText else { throw InvalidCheck(reason: "the result has no field \(other)") }
      let address = actual.leafText ?? ""
      let isSame = address.hasPrefix("0x") ? address.lowercased() == expected.lowercased() : address == expected
      return CheckResult(
        name: "\(path.asLabel) is the \(other.asLabel.lowercased())",
        passed: isSame && !address.isEmpty,
        detail: "Got \(address), expected \(expected)"
      )
    }
  }

  private func expectedValue() throws -> String {
    guard let value else { throw InvalidCheck(reason: "\(type) needs a value") }
    return value
  }
}
