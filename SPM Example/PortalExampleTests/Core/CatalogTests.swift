//
//  CatalogTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

/// Finds mistakes in `ExampleSpec` before a person or a test runs into them.
@MainActor
final class CatalogTests: XCTestCase {
  private lazy var spec = Result { try ExampleSpec(bundle: .main) }
  private var appSources: URL {
    URL(fileURLWithPath: #filePath).appendingPathComponent("../../../PortalExample").standardized
  }

  func testIDsAreUniqueAndEveryGroupExists() throws {
    let catalog = try spec.get().catalog
    XCTAssertEqual(Set(catalog.useCases.map(\.id)).count, catalog.useCases.count)
    for entry in catalog.useCases {
      XCTAssertNotNil(catalog.group(entry.group), entry.id)
    }
  }

  func testEveryAvailableUseCaseHasCodeAndEveryCodeHasAnEntry() throws {
    let available = try spec.get().catalog.useCases.filter { $0.platforms == .available }.map(\.id)
    let withCode = AppDependencies.useCases(
      PortalConnection(), server: CipherTextStore { throw NotSignedIn() }, sdkOptions: SDKOptionsInUse(options: { AppOptions() }, lines: { [] }),
      zeroXKey: nil, memory: ActionMemory(store: .standard), faucet: FaucetMemory(store: .standard), testNetworks: [], reviews: ActionReviews { true }, pages: SafariPages { nil }
    ) + clientAuthUseCases(
      auth: FakeClientAuth(), flow: ClientAuthFlow(), accounts: FakeSignIns(calls: Calls()), wallet: FakeWalletCalls(),
      redirectURL: { "" }, openBrowser: { _ in false }
    ) + qaUseCases(PortalConnection(), .fake()) + [BrowseDapp(browser: FakeDappBrowser(), pages: FakeDappPages())]
    XCTAssertEqual(Set(available), Set(withCode.map(\.id)))
  }

  /// A use case that no suite and no journey runs has to say so, or it is forgotten.
  func testEveryUseCaseIsTested() throws {
    let catalog = try spec.get().catalog
    let inJourneys = Set(catalog.journeys.flatMap(\.useCases))
    XCTAssertTrue(inJourneys.allSatisfy { catalog.entry($0) != nil })
    for entry in catalog.useCases where entry.platforms == .available {
      XCTAssertTrue(!entry.suites.isEmpty || inJourneys.contains(entry.id), entry.id)
    }
  }

  func testNoSuiteSpendsRealFundsByItself() throws {
    let catalog = try spec.get().catalog
    for entry in catalog.useCases where entry.risk == .mainnet {
      let suites = catalog.journeys.filter { $0.useCases.contains(entry.id) }.flatMap(\.suites) + entry.suites
      XCTAssertTrue(suites.allSatisfy { $0 == .mainnet || $0 == .onDemand }, entry.id)
    }
  }

  /// A list of assets or transactions stands in the data file as JSON, and in the input as its text.
  func testADefaultInputCanBeJSON() throws {
    let spec = try spec.get()
    let entry = try XCTUnwrap(spec.catalog.entry("send.fundWallet"))
    let text = try XCTUnwrap(spec.defaultInputs(for: entry, environment: .staging)["assets"])
    XCTAssertNotNil(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: String]], text)
  }

  func testEverySourceFileExists() throws {
    for entry in try spec.get().catalog.useCases {
      let file = appSources.appendingPathComponent(entry.source).path
      XCTAssertTrue(FileManager.default.fileExists(atPath: file), "\(entry.id) names \(entry.source)")
    }
  }

  /// Runs every check and highlight against a saved result, so a wrong path or pattern is found here.
  func testEveryCheckPassesOnItsSample() throws {
    let bundle = Bundle(for: Self.self)
    for entry in try spec.get().catalog.useCases where entry.platforms == .available {
      let url = try XCTUnwrap(bundle.url(forResource: entry.id, withExtension: "json", subdirectory: "samples"), "\(entry.id) has no sample")
      let sample = try ResultTree(JSONSerialization.jsonObject(with: Data(contentsOf: url)))
      for check in entry.checks {
        let result = try check.evaluate(sample)
        XCTAssertTrue(result.passed, "\(entry.id): \(result.name). \(result.detail)")
      }
      for path in entry.highlights {
        XCTAssertNotNil(sample[path], "\(entry.id) highlights \(path)")
      }
    }
  }

  /// A value from another use case is there only after that one ran, so both are tested in a journey.
  func testAnInputThatComesFromAnotherUseCaseIsTestedAfterIt() throws {
    let catalog = try spec.get().catalog
    let bundle = Bundle(for: Self.self)
    for entry in catalog.useCases {
      for source in entry.inputs.compactMap(\.from) {
        XCTAssertEqual(entry.suites, [], entry.id)
        let journeys = catalog.journeys.filter { $0.useCases.contains(entry.id) }
        XCTAssertFalse(journeys.isEmpty, entry.id)
        for journey in journeys {
          let earlier = journey.useCases.prefix { $0 != entry.id }
          XCTAssertTrue(earlier.contains(source.useCase), "\(journey.id) runs \(entry.id) without \(source.useCase)")
        }
        let url = try XCTUnwrap(bundle.url(forResource: source.useCase, withExtension: "json", subdirectory: "samples"), source.useCase)
        let sample = try ResultTree(JSONSerialization.jsonObject(with: Data(contentsOf: url)))
        XCTAssertNotNil(sample[source.path]?.leafText, "\(source.useCase) has no \(source.path)")
      }
    }
  }

  func testEveryDefaultInputHasAValue() throws {
    let spec = try spec.get()
    for environment in PortalEnvironment.allCases {
      for entry in spec.catalog.useCases {
        let inputs = try spec.defaultInputs(for: entry, environment: environment)
        for input in entry.inputs where input.type != .secret && input.startsEmpty != true && input.from == nil {
          XCTAssertFalse((inputs[input.name] ?? "").isEmpty, "\(entry.id).\(input.name) on \(environment)")
        }
        for input in entry.inputs where input.type == .network {
          XCTAssertTrue(spec.networks.contains { $0.id == input.default }, "\(entry.id).\(input.name)")
        }
      }
    }
  }
}
