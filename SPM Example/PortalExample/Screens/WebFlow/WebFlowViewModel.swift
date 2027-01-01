//
//  WebFlowViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Combine
import UIKit

/// The dApp on top of the app, while there is one.
@MainActor
final class WebFlowViewModel: ObservableObject, DappPages {
  @Published private(set) var page: DappPage?
  @Published private(set) var isLoaded = false
  @Published private(set) var problem: String?
  /// What the address field shows. The page changes it when it goes somewhere.
  @Published var address = ""

  private let browser: DappBrowserCalls
  private let openBrowser: (URL) -> Void
  private let closed = Answer<Void>()
  private var subscriptions: Set<AnyCancellable> = []

  init(browser: DappBrowserCalls, openBrowser: @escaping (URL) -> Void) {
    self.browser = browser
    self.openBrowser = openBrowser
  }

  func show(_ page: DappPage) async throws -> DappVisit {
    follow(page)
    defer {
      subscriptions = []
      self.page = nil
    }
    try await closed.next()
    // While the page is still there to be asked.
    return try await browser.visit(to: page)
  }

  func done() { closed.give(()) }
  func reload() { page?.webView?.reload() }

  func go() {
    let text = address.contains("://") ? address : "https://\(address)"
    if let url = URL(string: text) { page?.webView?.load(URLRequest(url: url)) }
  }

  func openInBrowser() {
    if let url = page?.webView?.url { openBrowser(url) }
  }

  private func follow(_ new: DappPage) {
    new.$isLoaded.sink { [weak self] in self?.isLoaded = $0 }.store(in: &subscriptions)
    new.$problem.sink { [weak self] in self?.problem = $0 }.store(in: &subscriptions)
    new.webView?.publisher(for: \.url).compactMap { $0?.absoluteString }
      .sink { [weak self] in self?.address = $0 }.store(in: &subscriptions)
    page = new
  }
}
