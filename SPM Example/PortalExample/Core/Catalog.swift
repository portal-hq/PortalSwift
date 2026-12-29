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
    /// The tools of the app itself, and the groups that have a screen of their own.
    enum Screen: String, Decodable { case sanity, logs, settings, clientAuth }

    let id: String
    let title: String
    /// The screen this group opens. `nil` for the one that lists its use cases.
    let screen: Screen?
  }

  let sections: [Section]
  let useCases: [CatalogEntry]
  let journeys: [Journey]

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

/// A named set of tests.
enum Suite: String, Codable {
  case smoke, quick, full, assisted, mainnet
  /// Use cases that go wrong on purpose, to prove that a report shows it.
  case selftest
  /// Not a suite: marks a use case that only a person starts.
  case onDemand

  var title: String { rawValue.capitalized }
}

/// Use cases that run in order with one user, each one building on those before it.
struct Journey: Decodable, Identifiable {
  /// `none` for a journey that signs in itself, `pair` for one of two normal users who take turns.
  enum Account: String, Decodable { case normal, smart, none, pair }

  /// The SDK options it runs with.
  struct Settings: Decodable, Equatable {
    let enclave: Bool
    let presignatures: Bool
    let preGeneratedWallet: Bool
  }

  let id: String
  let title: String
  let suites: [Suite]
  let account: Account
  /// `nil` when it runs with the options that are set.
  let settings: Settings?
  /// `nil` when both apps have it.
  let platforms: [String]?
  let useCases: [String]
}

/// One use case, as the catalog describes it.
struct CatalogEntry: Decodable, Identifiable {
  enum Shape: String, Decodable { case single, flow }
  enum Risk: String, Decodable { case read, testnet, mainnet, oneWay, assisted }
  enum Availability: String, Decodable { case available, later, never }
  /// The screen that opens for it.
  enum Screen: String, Decodable { case generic, clientAuth, builder, web }

  struct Input: Decodable, Identifiable {
    enum Kind: String, Decodable { case text, secret, address, amount, network, choice, json }

    /// A field in the last result of another use case.
    struct Source: Decodable {
      let useCase: String
      let path: String
    }

    let name: String
    let title: String
    let type: Kind
    let `default`: String?
    let choices: [String]?
    /// True for a value that only the person can give, so it has no default.
    let startsEmpty: Bool?
    /// Where the value comes from when another use case has to run first. Such a use case is tested
    /// in a journey, after that one.
    let from: Source?
    var id: String { name }
  }

  /// What a person has to do while it runs: tap a control, once another one is there.
  struct Answer: Decodable {
    let after: String
    let tap: String
  }

  /// The part of the work that no test can do, like approving a passkey prompt.
  struct Person: Decodable {
    let does: String
    /// The input that only the person can fill in.
    let types: String?
  }

  let id: String
  let group: String
  let title: String
  let summary: String
  let shape: Shape
  let risk: Risk
  let requires: [Requirement]
  /// A provider's sign-in page can open inside an iOS app, so some inputs exist on one platform only.
  @PerPlatform var inputs: [Input]
  let highlights: [String]
  let checks: [CheckSpec]
  /// The suites that run it on its own. A journey names its use cases itself.
  let suites: [Suite]
  @PerPlatform var platforms: Availability
  @PerPlatform var sdkCalls: [String]
  @PerPlatform var source: String
  let timeoutSeconds: Double?
  /// The outside company it depends on. `nil` for Portal's own features.
  let partner: String?
  let screen: Screen
  /// `nil` for a use case that needs nobody.
  let answer: Answer?
  let person: Person?

  /// How long a run may take before it is reported as failed.
  var timeLimit: TimeInterval {
    timeoutSeconds ?? (risk == .read ? 30 : 60)
  }
}

/// A value the two apps don't share. Written as `{ "ios": …, "android": … }`, or as one value
/// when it is the same on both. This is the one for iOS.
@propertyWrapper
struct PerPlatform<Value: Decodable>: Decodable {
  let wrappedValue: Value

  private enum CodingKeys: String, CodingKey { case ios }

  init(from decoder: Decoder) throws {
    if let shared = try? decoder.singleValueContainer().decode(Value.self) {
      wrappedValue = shared
    } else {
      wrappedValue = try decoder.container(keyedBy: CodingKeys.self).decode(Value.self, forKey: .ios)
    }
  }
}

/// One network of `ExampleSpec/networks.json`.
struct Network: Decodable, Identifiable {
  let id: String
  let name: String
  let family: String
  let isTestnet: Bool
  /// The address of a transaction's page, with `{hash}` where its hash goes.
  let explorer: String

  func page(ofTransaction hash: String) -> URL? {
    URL(string: explorer.replacingOccurrences(of: "{hash}", with: hash))
  }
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
  /// the environment, where a value can be a text or any JSON.
  ///
  /// `$USER_EMAIL` is different for each user, because an email can have one Firebase account only.
  /// `earlier` reads what another use case returned.
  func defaultInputs(
    for entry: CatalogEntry, environment: PortalEnvironment, username: String? = nil, earlier: (CatalogEntry.Input.Source) -> String? = { _ in nil }
  ) throws -> [String: String] {
    let dataFile = environment == .production ? "production" : "staging"
    var data = try JSONSerialization.jsonObject(with: Self.contents(of: dataFile, in: bundle, folder: "data")) as? [String: Any] ?? [:]
    data["USER_EMAIL"] = "\(username ?? "example")@example.com"
    return entry.inputs.reduce(into: [:]) { result, input in
      let value = input.from.flatMap(earlier) ?? input.default ?? ""
      result[input.name] = value.hasPrefix("$") ? data[String(value.dropFirst())].map(Self.text) ?? "" : value
    }
  }

  private static func text(_ value: Any) -> String { value as? String ?? ResultTree(value).json }

  private static func read<Value: Decodable>(_ name: String, in bundle: Bundle) throws -> Value {
    try JSONDecoder().decode(Value.self, from: contents(of: name, in: bundle))
  }

  private static func contents(of name: String, in bundle: Bundle, folder: String? = nil) throws -> Data {
    guard let url = bundle.url(forResource: name, withExtension: "json", subdirectory: folder) else {
      throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "\(name).json"])
    }
    return try Data(contentsOf: url)
  }
}
