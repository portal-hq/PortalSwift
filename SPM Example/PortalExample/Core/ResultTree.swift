//
//  ResultTree.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Any value the SDK returns, as a tree of named fields. The summary, the JSON tab and the checks
/// all read this tree, so no SDK type needs its own code to be shown.
indirect enum ResultTree: Equatable {
  struct Field: Equatable {
    let name: String
    let value: ResultTree
  }

  case null
  case bool(Bool)
  case number(String)
  case text(String)
  case list([ResultTree])
  case object([Field])

  init(_ value: Any) {
    self.init(value, depth: 0)
  }

  private init(_ value: Any, depth: Int) {
    let mirror = Mirror(reflecting: value)
    if mirror.displayStyle == .optional {
      self = mirror.children.first.map { ResultTree($0.value, depth: depth) } ?? .null
      return
    }
    // The SDK's box for JSON of any shape. Only what is in it matters.
    if "\(type(of: value))" == "AnyCodable", let content = mirror.children.first {
      self = ResultTree(content.value, depth: depth)
      return
    }
    // Objects can point back at each other, so the tree has a floor.
    guard depth < 12 else {
      self = .text("…")
      return
    }

    switch value {
    case let tree as ResultTree: self = tree
    case is NSNull: self = .null
    case let text as String: self = .text(text)
    case let number as NSNumber:
      self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.stringValue)
    case let url as URL: self = .text(url.absoluteString)
    case let date as Date: self = .text(date.formatted(.iso8601))
    case let data as Data: self = .text("0x" + data.map { String(format: "%02x", $0) }.joined())
    case let raw as any RawRepresentable: self = ResultTree(raw.rawValue, depth: depth + 1)
    case let list as [Any]: self = .list(list.map { ResultTree($0, depth: depth + 1) })
    case let map as [AnyHashable: Any]:
      let fields = map.map { Field(name: ResultTree($0.key.base).leafText ?? "\($0.key)", value: ResultTree($0.value, depth: depth + 1)) }
      self = .object(fields.sorted { $0.name < $1.name })
    default: self = Self.reflect(value, mirror, depth: depth)
    }
  }

  private static func reflect(_ value: Any, _ mirror: Mirror, depth: Int) -> ResultTree {
    var children: [Mirror.Child] = []
    var current: Mirror? = mirror
    while let level = current {
      children = Array(level.children) + children
      current = level.superclassMirror
    }
    guard !children.isEmpty else { return .text("\(value)") }
    return .object(children.enumerated().map { index, child in
      Field(name: child.label ?? "\(index)", value: ResultTree(child.value, depth: depth + 1))
    })
  }
}

extension ResultTree {
  /// The value at a path like `metadata.addresses.0`, or `nil` when there is none.
  subscript(path: String) -> ResultTree? {
    path.split(separator: ".").reduce(self) { node, key in
      switch node {
      case let .object(fields)?: return fields.first { $0.name == key }?.value
      case let .list(items)?: return Int(key).flatMap { items.indices.contains($0) ? items[$0] : nil }
      default: return nil
      }
    }
  }

  /// The text of a single value, or `nil` for a list or an object.
  var leafText: String? {
    switch self {
    case .null: return "null"
    case let .bool(value): return "\(value)"
    case let .number(text), let .text(text): return text
    case .list, .object: return nil
    }
  }

  /// The value on one line. An object keeps its JSON.
  var shortText: String {
    guard case let .list(items) = self else { return leafText ?? json }
    return items.isEmpty ? "None" : items.map(\.shortText).joined(separator: ", ")
  }

  /// The texts of every field, at any depth, whose name `isMatch` accepts.
  func texts(inFields isMatch: (String) -> Bool) -> [String] {
    switch self {
    case let .object(fields):
      return fields.flatMap { field in
        (isMatch(field.name) ? field.value.leafText.map { [$0] } : nil) ?? field.value.texts(inFields: isMatch)
      }
    case let .list(items): return items.flatMap { $0.texts(inFields: isMatch) }
    default: return []
    }
  }

  var isEmpty: Bool {
    switch self {
    case .null: return true
    case let .text(text): return text.isEmpty
    case let .list(items): return items.isEmpty
    case let .object(fields): return fields.isEmpty
    case .bool, .number: return false
    }
  }

  var json: String { json(indent: "") }

  private func json(indent: String) -> String {
    let inner = indent + "  "
    switch self {
    case .null, .bool, .number: return leafText ?? "null"
    case let .text(text): return Self.quoted(text)
    case let .list(items):
      if items.isEmpty { return "[]" }
      return "[\n" + items.map { inner + $0.json(indent: inner) }.joined(separator: ",\n") + "\n\(indent)]"
    case let .object(fields):
      if fields.isEmpty { return "{}" }
      return "{\n" + fields.map { "\(inner)\(Self.quoted($0.name)): \($0.value.json(indent: inner))" }.joined(separator: ",\n") + "\n\(indent)}"
    }
  }

  private static func quoted(_ text: String) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    return (try? encoder.encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
  }
}
