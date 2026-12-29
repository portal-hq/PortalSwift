//
//  DappBrowserAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift
import WebKit

/// Opens a dApp in the SDK's web view, which gives the page the user's wallet.
@MainActor
struct DappBrowserAPI: DappBrowserCalls {
  let connection: PortalConnection

  func open(_ address: URL) throws -> DappPage {
    let portal = try connection.portal()
    let page = DappPage()

    // docs:start dapp-browser
    let webView = PortalWebView(
      portal: portal,
      url: address,
      // It isn't always called on the main thread.
      onError: { result in Task { @MainActor in page.failed(result.error) } },
      onPageStart: { page.isLoaded = false },
      onPageComplete: { page.isLoaded = true }
    )
    // Without a delegate that allows them, no page loads.
    webView.delegate = AllowEveryPage()
    // docs:end dapp-browser

    // The SDK makes no web view for a user without a wallet.
    guard webView.webView != nil else { throw DappError.noWallet }
    page.viewController = webView
    page.webView = webView.webView
    return page
  }

  /// Asks for the wallets on the page, as a dApp does, and takes Portal's. `window.ethereum` could be another one by now,
  /// because some pages put their own there.
  private let script = """
  const wallets = [];
  const add = (event) => wallets.push(event.detail);
  window.addEventListener('eip6963:announceProvider', add);
  window.dispatchEvent(new Event('eip6963:requestProvider'));
  window.removeEventListener('eip6963:announceProvider', add);
  const wallet = wallets.find((one) => one.info.rdns === 'io.portalhq');
  return wallet ? (await wallet.provider.request({ method: 'eth_accounts' }))[0] : null;
  """

  /// Asks the page which wallet it sees.
  func visit(to page: DappPage) async throws -> DappVisit {
    guard let webView = page.webView else { throw DappError.noWallet }
    let account: String?
    do {
      account = try await webView.callAsyncJavaScript(script, contentWorld: .page) as? String
    } catch {
      throw DappError.page((error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription)
    }
    let addresses = try await connection.portal().addresses
    return DappVisit(
      address: webView.url?.absoluteString ?? "",
      title: webView.title ?? "",
      loaded: page.isLoaded,
      account: account ?? "",
      expectedAccount: (addresses[.eip155] ?? nil) ?? ""
    )
  }
}

/// A dApp in the web view.
@MainActor
final class DappPage: ObservableObject {
  /// True from when the page has loaded until it starts to load another one.
  @Published var isLoaded = false
  /// The last thing that went wrong, for example a signature the user rejected.
  @Published private(set) var problem: String?
  var viewController: UIViewController?
  var webView: WKWebView?

  func failed(_ error: Error?) {
    guard let error else { return }
    problem = "\(error.displayType): \(error.displayMessage)"
  }
}

/// How a visit to a dApp ended.
struct DappVisit {
  let address: String
  let title: String
  let loaded: Bool
  /// The wallet the page sees.
  let account: String
  let expectedAccount: String
}

enum DappError: LocalizedError {
  case noWallet
  /// The page answered with an error.
  case page(String)

  var errorDescription: String? {
    switch self {
    case .noWallet: return "The dApp browser needs a wallet. Create one first"
    case let .page(message): return "The page couldn't read the wallet: \(message)"
    }
  }
}

/// The app can stop a page from opening here. This one lets all of them open.
private final class AllowEveryPage: NSObject, PortalWebViewDelegate {
  func webView(
    _: WKWebView, decidePolicyFor _: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    decisionHandler(.allow)
  }
}

/// The browser calls the use case needs. Tests replace it with a fake.
@MainActor
protocol DappBrowserCalls {
  func open(_ address: URL) throws -> DappPage
  func visit(to page: DappPage) async throws -> DappVisit
}
