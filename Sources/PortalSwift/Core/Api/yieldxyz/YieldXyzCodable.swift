//
//  YieldXyzCodable.swift
//  PortalSwift
//
//  Created by Portal Labs
//

import AnyCodable
import Foundation

/// A `String`-backed, Codable enum that decodes unrecognized values to a designated `unknownValue`
/// instead of throwing.
///
/// Yield.xyz (StakeKit) is an external provider that periodically adds new action/transaction and
/// opportunity types. Without this, a single unrecognized value would fail decoding of the entire
/// response (e.g. an `enter`/`exit`/`discover` payload), breaking otherwise-usable operations.
public protocol YieldXyzUnknownTolerantEnum: RawRepresentable, Codable where RawValue == String {
  /// The case returned when the decoded raw value is not recognized.
  static var unknownValue: Self { get }
}

public extension YieldXyzUnknownTolerantEnum {
  init(from decoder: Decoder) throws {
    let rawValue = try decoder.singleValueContainer().decode(String.self)
    self = Self(rawValue: rawValue) ?? Self.unknownValue
  }
}

/// Decodes Yield.xyz's `unsignedTransaction`, which is a string, an object (for some non-EVM chains),
/// or `null`.
enum YieldXyzUnsignedTransaction {
  /// Returns a string as is, any other JSON value re-encoded as JSON text (keys sorted, slashes not
  /// escaped, numbers possibly written differently), and `nil` when the key is missing or `null`.
  static func decodeIfPresent<K: CodingKey>(from container: KeyedDecodingContainer<K>, forKey key: K) throws -> String? {
    guard container.contains(key) else { return nil }
    if try container.decodeNil(forKey: key) { return nil }
    if let string = try? container.decode(String.self, forKey: key) { return string }
    let value = try container.decode(AnyCodable.self, forKey: key)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try String(decoding: encoder.encode(value), as: UTF8.self)
  }
}
