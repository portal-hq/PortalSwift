//
//  Catalog.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Everything the app can do, read from `ExampleSpec/catalog.json`. The Android app reads the
/// same file, so both show the same features and test them the same way.
struct Catalog: Decodable {
  struct Section: Decodable, Identifiable {
    let title: String
    let groups: [Group]
    var id: String { title }
  }

  struct Group: Decodable, Identifiable, Hashable {
    /// The tools of the app itself.
    enum Screen: String, Decodable { case logs, settings }

    let id: String
    let title: String
    /// The screen this group opens. `nil` for a group of use cases.
    let screen: Screen?
  }

  let sections: [Section]
  let useCases: [CatalogEntry]

  func group(_ id: String) -> Group? {
    sections.lazy.flatMap(\.groups).first { $0.id == id }
  }

  func entries(in groupID: String) -> [CatalogEntry] {
    useCases.filter { $0.group == groupID }
  }

  func entry(_ id: String) -> CatalogEntry? {
    useCases.first { $0.id == id }
  }
}

/// One use case, as the catalog describes it.
struct CatalogEntry: Decodable, Identifiable {
  enum Shape: String, Decodable { case single, flow }
  enum Risk: String, Decodable { case read, testnet, mainnet, oneWay, assisted }
  enum Availability: String, Decodable { case available, later, never }

  struct Input: Decodable, Identifiable {
    enum Kind: String, Decodable { case text, secret, address, amount, network, choice, json }

    let name: String
    let title: String
    let type: Kind
    let `default`: String?
    let choices: [String]?
    var id: String { name }
  }

  let id: String
  let group: String
  let title: String
  let summary: String
  let shape: Shape
  let risk: Risk
  let requires: [Requirement]
  let inputs: [Input]
  let highlights: [String]
  let checks: [CheckSpec]
  let suites: [String]
  let platforms: PerPlatform<Availability>
  let sdkCalls: [String]
  let source: PerPlatform<String>
  let timeoutSeconds: Double?

  /// How long a run may take before it is reported as failed.
  var timeLimit: TimeInterval {
    timeoutSeconds ?? (risk == .read ? 30 : 60)
  }
}

/// A value the two apps don't share. Written as `{ "ios": …, "android": … }`, or as one value
/// when it is the same on both.
struct PerPlatform<Value: Decodable>: Decodable {
  let ios: Value

  private enum CodingKeys: String, CodingKey { case ios }

  init(from decoder: Decoder) throws {
    if let shared = try? decoder.singleValueContainer().decode(Value.self) {
      ios = shared
    } else {
      ios = try decoder.container(keyedBy: CodingKeys.self).decode(Value.self, forKey: .ios)
    }
  }
}

/// One network of `ExampleSpec/networks.json`.
struct Network: Decodable, Identifiable {
  let id: String
  let name: String
  let family: String
  let isTestnet: Bool
}

/// The spec files that ship inside the app.
struct ExampleSpec {
  let catalog: Catalog
  let networks: [Network]
  private let bundle: Bundle

  init(bundle: Bundle) throws {
    self.bundle = bundle
    self.catalog = try Self.read("catalog", in: bundle)
    self.networks = try Self.read("networks", in: bundle)
  }

  /// The inputs a use case starts with. A default written as `$NAME` comes from the data file of
  /// the environment.
  func defaultInputs(for entry: CatalogEntry, environment: PortalEnvironment) throws -> [String: String] {
    let dataFile = environment == .production ? "production" : "staging"
    let data: [String: String] = try Self.read(dataFile, in: bundle, folder: "data")
    return entry.inputs.reduce(into: [:]) { result, input in
      let value = input.default ?? ""
      result[input.name] = value.hasPrefix("$") ? data[String(value.dropFirst())] ?? "" : value
    }
  }

  private static func read<Value: Decodable>(_ name: String, in bundle: Bundle, folder: String? = nil) throws -> Value {
    guard let url = bundle.url(forResource: name, withExtension: "json", subdirectory: folder) else {
      throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "\(name).json"])
    }
    return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
  }
}
