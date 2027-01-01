//
//  SafariPages.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SafariServices

/// Shows a page of a partner, where the user pays or proves who they are.
protocol PartnerPages: Sendable {
  /// Returns when the user closes the page.
  @MainActor func show(_ page: URL) async throws
}

/// Shows the page in the browser that opens inside the app. A web view of the app itself would not do,
/// because the partners' payment and identity steps need a real browser.
@MainActor
final class SafariPages: NSObject, PartnerPages, SFSafariViewControllerDelegate {
  struct NoWindow: LocalizedError {
    var errorDescription: String? { "The app has no window to show the page in" }
  }

  private let window: () -> UIWindow?
  private let closed = Answer<Void>()

  init(window: @escaping () -> UIWindow?) {
    self.window = window
  }

  func show(_ page: URL) async throws {
    guard var top = window()?.rootViewController else { throw NoWindow() }
    while let above = top.presentedViewController {
      top = above
    }
    let safari = SFSafariViewController(url: page)
    safari.delegate = self
    top.present(safari, animated: true)
    do {
      try await closed.next()
    } catch {
      // The run was stopped, so nobody waits for the page any more.
      safari.dismiss(animated: true)
      throw error
    }
  }

  nonisolated func safariViewControllerDidFinish(_: SFSafariViewController) {
    Task { @MainActor in closed.give(()) }
  }
}
