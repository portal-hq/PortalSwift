//
//  BrowseDapp.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Opens a dApp and stays with it until the user is done.
struct BrowseDapp: UseCase {
  let id = "dapp.browser"
  let browser: DappBrowserCalls
  let pages: DappPages

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let text = try run.input("url")
    guard let address = URL(string: text), address.isSafe else { throw NotAWebAddress(text: text) }

    let page = try await run.step("Open the page") { try await browser.open(address) }
    let visit = try await run.wait("Browse, then tap Done") { try await pages.show(page) }
    return UseCaseOutput(visit)
  }
}

struct NotAWebAddress: LocalizedError {
  let text: String
  var errorDescription: String? { "“\(text)” isn't an address that starts with https://, or http:// for your own computer" }
}

private extension URL {
  /// A dApp that runs on the developer's own computer has no certificate.
  var isSafe: Bool { scheme == "https" || (scheme == "http" && (host == "localhost" || host == "127.0.0.1")) }
}

/// Shows a dApp on top of the app. Tests replace it with a fake.
@MainActor
protocol DappPages {
  /// Returns when the user closes the page.
  func show(_ page: DappPage) async throws -> DappVisit
}
