//
//  Masker.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Text with its sensitive parts marked, so the same text can be shown either way.
struct MaskedText: Equatable {
  struct Part: Equatable {
    let text: String
    let isSensitive: Bool
  }

  static let dots = "••••••••"

  private(set) var parts: [Part]

  /// What is shown while sensitive data is hidden.
  var hidden: String { parts.map { $0.isSensitive ? Self.dots : $0.text }.joined() }

  func text(showingSensitive: Bool) -> String {
    showingSensitive ? parts.map(\.text).joined() : hidden
  }

  /// Hides `secret` in the parts that are still visible.
  func hiding(_ secret: String) -> MaskedText {
    MaskedText(parts: parts.flatMap { part in
      part.isSensitive ? [part] : MaskedText.split(part.text, at: part.text.ranges(of: secret)).parts
    })
  }

  /// The first part of a very long text.
  func shortened(to limit: Int) -> MaskedText {
    let length = parts.reduce(0) { $0 + $1.text.count }
    guard length > limit else { return self }
    var left = limit
    var kept: [Part] = []
    for part in parts where left > 0 {
      kept.append(Part(text: String(part.text.prefix(left)), isSensitive: part.isSensitive))
      left -= part.text.count
    }
    return MaskedText(parts: kept + [Part(text: "… (\(length) characters)", isSensitive: false)])
  }

  static func split(_ text: String, at ranges: [Range<String.Index>]) -> MaskedText {
    var parts: [Part] = []
    var position = text.startIndex
    for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) where range.upperBound > position {
      let start = max(range.lowerBound, position)
      if start > position {
        parts.append(Part(text: String(text[position ..< start]), isSensitive: false))
      }
      parts.append(Part(text: String(text[start ..< range.upperBound]), isSensitive: true))
      position = range.upperBound
    }
    if position < text.endIndex {
      parts.append(Part(text: String(text[position...]), isSensitive: false))
    }
    return MaskedText(parts: parts)
  }
}

/// Saving a text writes only what `hidden` shows, so nothing that is saved or shared can carry a
/// sensitive value by accident. `LogFiles` keeps the real values, in a file of their own.
extension MaskedText: Codable {
  init(from decoder: Decoder) throws {
    let text = try decoder.singleValueContainer().decode(String.self)
    self.init(parts: [Part(text: text, isSensitive: false)])
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(hidden)
  }

  var sensitiveValues: [String] { parts.filter(\.isSensitive).map(\.text) }

  /// Puts back the values that saving left out.
  func restoring(_ values: [String]) -> MaskedText {
    let visible = hidden.components(separatedBy: Self.dots)
    guard !values.isEmpty, visible.count == values.count + 1 else { return self }
    let restored = zip(visible, values).flatMap { [Part(text: $0, isSensitive: false), Part(text: $1, isSensitive: true)] }
    return MaskedText(parts: (restored + [Part(text: visible[values.count], isSensitive: false)]).filter { !$0.text.isEmpty })
  }
}

/// Finds the sensitive values in a text: the ones the app was told about, and anything that looks
/// like a credential by its name.
final class Masker: @unchecked Sendable {
  /// Field names whose value is always sensitive.
  private static let fields = [
    "clientApiKey", "apiKey", "x-api-key", "authorization", "clientSessionToken", "accessToken", "refreshToken",
    "idToken", "userJwt", "totpLink", "secret", "password", "cipherText", "privateKey", "encryptionKey",
    "decryptionKey", "share", "orgShare", "signingShare", "backupShare", "dkgResult", "username", "email",
    "redirectUrl", "widgetUrl", "hostedUrl"
  ]

  /// `token` is a credential in one place and an asset in another. A symbol like `USDC`, an EVM
  /// address or an object with fields of its own is an asset.
  private static let asset = #"(?:0x[0-9a-fA-F]{40}|[A-Za-z0-9.]{1,12}|[\{\[]+)"#

  /// A field with no value, or with fields of its own, has nothing to hide itself.
  private static let nothing = #"(?:null|nil|[\{\[\]]+)"#

  /// A signing share is made of numbers this long. Amounts are shorter. Hex data can have as many
  /// digits in a row, so only a whole number counts.
  private static let shareNumber = #"(?<![0-9A-Za-z])\d{60,}(?![0-9A-Za-z])"#

  /// The cipher text of a backup is one word of about 24,000 characters. Nothing else that is
  /// logged is close to that.
  private static let cipherText = "[A-Za-z0-9+/=_-]{5000,}+"

  /// Matches a share's numbers, a cipher text, `Bearer <value>`, and `"field": "value"` with or without quotes, escaped or not.
  /// `Authorization: Bearer <value>` has two words after the name, so the scheme is stepped over.
  private static let pattern: NSRegularExpression? = {
    let names = fields.map(NSRegularExpression.escapedPattern).joined(separator: "|")
    let isField = #"\\*"?\s*[:=]\s*"#
    let start = "(?<![A-Za-z0-9_-])"
    return try? NSRegularExpression(
      pattern: #"(\#(shareNumber))|(\#(cipherText))|\bBearer\s+([^\s"'\\,]+)"#
        + #"|\#(start)(?:\#(names))\#(isField)(?:(?:Bearer|Basic)\s+)?(?:\\*"((?:[^"\\]|\\[^"])*)|(?!\#(nothing)(?:[\s"\\,}\)]|$))([^\s"\\,}\)]+))"#
        + #"|\#(start)token\#(isField)\\*"?(?!\#(asset)(?:[\s"\\,}\)]|$))([^\s"\\,}\)]+)"#,
      options: .caseInsensitive
    )
  }()

  /// Called with each new secret, so text that was masked before can hide it too.
  var onNewSecret: (String) -> Void = { _ in }

  private let lock = NSLock()
  private var secrets: Set<String> = []

  /// Hides `secret` wherever it appears from now on. Very short values are ignored, because
  /// hiding them would blank out unrelated text.
  func add(secret: String) {
    guard secret.count >= 6 else { return }
    lock.lock()
    let isNew = secrets.insert(secret).inserted
    lock.unlock()
    if isNew { onNewSecret(secret) }
  }

  func isSensitive(field: String) -> Bool {
    Self.fields.contains { $0.caseInsensitiveCompare(field) == .orderedSame }
  }

  func mask(_ text: String) -> MaskedText {
    var ranges: [Range<String.Index>] = []
    let whole = NSRange(text.startIndex..., in: text)
    Self.pattern?.enumerateMatches(in: text, range: whole) { match, _, _ in
      guard let match else { return }
      ranges += (1 ..< match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text) }
    }
    lock.lock()
    let known = secrets
    lock.unlock()
    for secret in known {
      ranges += text.ranges(of: secret)
    }
    return .split(text, at: ranges.filter { !$0.isEmpty })
  }

  /// Masks the value of a field, whose name can make it sensitive.
  func mask(_ value: String, in field: String) -> MaskedText {
    isSensitive(field: field) ? MaskedText(parts: [.init(text: value, isSensitive: true)]) : mask(value)
  }
}
