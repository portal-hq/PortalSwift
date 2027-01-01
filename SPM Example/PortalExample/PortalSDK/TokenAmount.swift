//
//  TokenAmount.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Trading services take amounts in a token's smallest unit, as a whole number. 0.1 MON is
/// 100000000000000000, because MON has 18 decimals.
enum TokenAmount {
  static func smallestUnits(_ amount: String, decimals: Int) throws -> String {
    let parts = amount.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    let whole = parts[0], fraction = parts.count > 1 ? parts[1] : ""
    let digits = whole + fraction
    guard parts.count <= 2, !digits.isEmpty, digits.allSatisfy({ ("0" ... "9").contains($0) }), fraction.count <= decimals else {
      throw TokenAmountError(amount: amount, decimals: decimals)
    }
    let units = (digits + String(repeating: "0", count: decimals - fraction.count)).drop { $0 == "0" }
    return units.isEmpty ? "0" : String(units)
  }

  /// The other way: 1500000 of a token with 6 decimals is 1.5.
  static func amount(ofUnits units: Decimal, decimals: Int) -> String {
    NSDecimalNumber(decimal: units / pow(10, decimals)).stringValue
  }
}

struct TokenAmountError: LocalizedError {
  let amount: String
  let decimals: Int
  var errorDescription: String? { "\"\(amount)\" isn't an amount with at most \(decimals) decimals" }
}
