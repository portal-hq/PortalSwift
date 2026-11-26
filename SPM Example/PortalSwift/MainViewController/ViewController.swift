//
//  ViewController.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import AnyCodable
import FirebaseAuth
import os.log
import PortalSwift
import SwiftUI
import UIKit

/// The PortalEx custodian user this screen is signed in as.
///
/// `exchangeUserId` is a `String` rather than an `Int` because it is only ever used as a path
/// segment (`/mobile/<id>/cipher-text`) and because two producers disagree about its wire type:
/// `/mobile/signin` returns a JSON number, while `/clients/register` — the Client Auth registration
/// route — returns a string on some deployments and a number on others. Decoding leniently here
/// means the difference is reconciled once, at the boundary, instead of at every call site.
///
/// Client Auth adoption synthesizes one of these with a blank `clientApiKey`, which
/// `resolveCredentialSource` reads as *absent* — the session is the credential on that path.
struct UserResult: Codable {
  var clientApiKey: String
  var clientId: String
  var exchangeUserId: String
  var username: String

  enum CodingKeys: String, CodingKey {
    case clientApiKey
    case clientId
    case exchangeUserId
    case username
  }

  init(clientApiKey: String, clientId: String, exchangeUserId: String, username: String) {
    self.clientApiKey = clientApiKey
    self.clientId = clientId
    self.exchangeUserId = exchangeUserId
    self.username = username
  }

  /// Accepts `exchangeUserId` as either a JSON string or a JSON number.
  ///
  /// A string is taken verbatim — it is already the exact path segment the custodian issued, and
  /// re-parsing `"42.0"` as a number would rewrite an id the server chose. A number goes through
  /// `normalizeExchangeUserId`, which is what stops `619692` becoming `"619692.0"` and
  /// `1e15` becoming `"1e+15"`; neither resolves as a custodian route. Anything else (an object, an
  /// array, a bool) throws, because a silently-empty id would produce `/mobile//cipher-text`.
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.clientApiKey = try container.decode(String.self, forKey: .clientApiKey)
    self.clientId = try container.decode(String.self, forKey: .clientId)
    self.username = try container.decode(String.self, forKey: .username)

    if let text = try? container.decode(String.self, forKey: .exchangeUserId) {
      self.exchangeUserId = text
    } else {
      let number = try container.decode(Double.self, forKey: .exchangeUserId)
      guard let normalized = normalizeExchangeUserId(.number(number)) else {
        throw DecodingError.dataCorruptedError(
          forKey: .exchangeUserId,
          in: container,
          debugDescription: "exchangeUserId is not a usable identifier"
        )
      }
      self.exchangeUserId = normalized
    }
  }
}

struct CipherTextResult: Codable {
  var cipherText: String
}

struct OrgShareResult: Codable {
  var orgShare: String
}

struct SignUpBody: Codable {
  var username: String
}

struct ProviderRequest {
  var method: PortalRequestMethod
  var params: [Any]
}

struct WalletAddress {
  let type: String
  let address: String
  let namespace: PortalNamespace
}

@available(iOS 16.0, *)
class ViewController: UIViewController, UITextFieldDelegate {
  var activityIndicator: UIActivityIndicatorView!
  var overlayView: UIView!

  // Static information
  @IBOutlet var addressInformation: UITextView?
  @IBOutlet var ethBalanceInformation: UITextView?
  @IBOutlet var statusLabel: UILabel?

  // Buttons
  @IBOutlet var dappBrowserButton: UIButton?
  @IBOutlet var testSimulateTransactionButton: UIButton?
  @IBOutlet var generateButton: UIButton?
  @IBOutlet var generateSolanaButton: UIButton!
  @IBOutlet var logoutButton: UIButton?
  @IBOutlet var portalConnectButton: UIButton?

  @IBOutlet var personalSignButton: UIButton?
  @IBOutlet var rawSignButton: UIButton?
  @IBOutlet var signButton: UIButton?
  @IBOutlet var signUserOperationButton: UIButton?
  @IBOutlet var signInButton: UIButton?
  @IBOutlet var signUpButton: UIButton?
  @IBOutlet var testButton: UIButton?
  @IBOutlet var deleteKeychainButton: UIButton?
  @IBOutlet var testNFTsTrxsBalancesSimTrxButton: UIButton?
  @IBOutlet var testTransactionDetailsButton: UIButton?
  @IBOutlet var ejectButton: UIButton?
  @IBOutlet var ejectAllButton: UIButton?
  @IBOutlet var receiveAssetButton: UIButton?
  @IBOutlet var sendAssetButton: UIButton?
  @IBOutlet var generateSolanaAndBackupShares: UIButton!

  @IBOutlet var passkeyBackupButton: UIButton?
  @IBOutlet var passkeyRecoverButton: UIButton?
  @IBOutlet var passwordBackupButton: UIButton!
  @IBOutlet var passwordRecoverButton: UIButton!
  @IBOutlet var gdriveBackupButton: UIButton!
  @IBOutlet var gdriveRecoverButton: UIButton!
  @IBOutlet var iCloudBackupButton: UIButton!
  @IBOutlet var iCloudRecoverButton: UIButton!

  @IBOutlet var firebaseAuthButton: UIButton!
  private var auth0AuthButton: UIButton?

  // Client Auth. Implicitly unwrapped because that is what an `@IBOutlet` is; every other force
  // unwrap in this file's new code is a bug.
  @IBOutlet var clientAuthButton: UIButton!
  @IBOutlet var clientAuthStatusLabel: UILabel!

  // Send form
  @IBOutlet public var sendAddress: UITextField?
  @IBOutlet public var sendButton: UIButton?
  @IBOutlet public var sendUniButton: UIButton?
  @IBOutlet public var username: UITextField?
  @IBOutlet public var url: UITextField?

  // Yield buttons
  @IBOutlet var discoverYieldsButton: UIButton!
  @IBOutlet var enterYieldButton: UIButton!
  @IBOutlet var getYieldPositionButton: UIButton!
  @IBOutlet var manageYieldButton: UIButton!
  @IBOutlet var exitYieldButton: UIButton!

  public var user: UserResult?

  private var refreshBalanceTimer: Timer?

  /// Internal, not private: `ViewController+ClientAuth.swift` reads it, and `private` is
  /// file-scoped.
  var config: ApplicationConfiguration? {
    get {
      return Settings.shared.portalConfig.appConfig
    }
    set(config) {
      Settings.shared.portalConfig.appConfig = config
    }
  }

  var portal: PortalProtocol? {
    get {
      if let appDelegate = UIApplication.shared.delegate as? PortalExampleAppDelegate {
        return appDelegate.portal
      }

      return nil
    }
    set(portal) {
      if var appDelegate = UIApplication.shared.delegate as? PortalExampleAppDelegate {
        appDelegate.portal = portal
      }
    }
  }

  let logger = Logger()
  /// Internal for the same reason as `config`: the Client Auth extension posts through it.
  let requests = PortalRequests()

  /// Guards the launch-time session restore so it runs once per screen, not on every appearance.
  ///
  /// `viewDidAppear` is the right place to *start* it — a restore begun in `viewDidLoad` would race
  /// a nil `view.window` and lose the passkey anchor — but it fires again after every modal
  /// dismissal, and re-restoring would re-register Portal behind a session that is already adopted.
  private var didStartClientAuthRestore = false

  let successStatus = "✅ Success"
  let failureStatus = "❌ Failure"
  private var currentAddresses: [WalletAddress] = []

  // MARK: - Trading Configuration

  private enum TradingConfig {
    static let fromChainId = "eip155:143" // Monad Mainnet
    static let toChainId = "eip155:143" // Monad Mainnet
    static let fromToken = "MON"
    static let toToken = "USDC"
    static let fromAmount = "0.1"
  }

  // Set up the scroll view
  @IBOutlet var scrollView: UIScrollView!
  override func viewDidLoad() {
    super.viewDidLoad()

    // Set up UI components
    self.prepareUIComponents()

    // Floating entry point for the Auth0 BYO Auth test screen.
    self.setupAuth0EntryButton()

    // Set proper visibility states
    self.updateUIComponents()
    self.updateClientAuthUi()
    self.installClientAuthLaunchURLHandler()
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)

    // Re-applied here, not only from `registerPortal()`: the window is nil while the view is still
    // being loaded, and a Portal registered on the launch path would otherwise never get an anchor.
    if let window = view.window {
      try? self.portal?.setPasskeyAuthenticationAnchor(window)
    }

    if !self.didStartClientAuthRestore {
      self.didStartClientAuthRestore = true
      self.restoreClientAuthSession()
    }

    self.clientAuthViewDidAppear()
  }

  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    textField.resignFirstResponder()
    textField.endEditing(true)

    return true
  }

  override func didReceiveMemoryWarning() {
    super.didReceiveMemoryWarning()
  }

  override func prepare(for segue: UIStoryboardSegue, sender _: Any?) {
    if let connectViewController = segue.destination as? ConnectViewController {
      connectViewController.portal = self.portal
    }

    if let webViewController = segue.destination as? WebViewController {
      webViewController.portal = self.portal
      webViewController.url = self.url?.text
    }
  }

  /***********************************************
   * Portal functions
   ***********************************************/

  public func backup(_ userId: String, withMethod: BackupMethods) async throws -> String {
    guard let portal else {
      self.logger.error("ViewController.backup() - Portal not initialized. Please call registerPortal().")
      throw PortalExampleAppError.portalNotInitialized()
    }
    guard let config else {
      self.logger.error("ViewController.backup() - Application configuration not set.")
      throw PortalExampleAppError.configurationNotSet()
    }
    guard let client = try await portal.client else {
      self.logger.error("ViewController.backup() - Client unavailable.")
      throw PortalExampleAppError.clientInformationUnavailable()
    }

    // Resolved BEFORE the MPC backup, not after: `backupWallet` registers a backup share pair as it
    // runs, so discovering afterwards that the ciphertext has nowhere to go orphans that pair.
    let storage = try resolveBackupShareStorage(
      exchangeUserId: userId,
      isBackupWithPortalEnabled: client.environment?.backupWithPortalEnabled ?? false,
      isBuiltWithBackupWithPortal: Settings.shared.isBuiltWithBackupWithPortal
    )

    self.logger.debug("ViewController.backup() - Starting backup...")
    let (cipherText, storageCallback) = try await portal.backupWallet(withMethod) { status in
      self.logger.debug("ViewController.backup() - Backup progress callback with status: \(status.status.rawValue), \(status.done)")
    }

    guard case let .custodian(exchangeUserId) = storage else {
      // Backup-with-Portal: Portal already holds the ciphertext, and posting it at the demo
      // custodian too would address it by an `exchangeUserId` such an environment need not have.
      return ""
    }

    guard let url = URL(string: "\(config.custodianServerUrl)/mobile/\(exchangeUserId)/cipher-text") else {
      throw URLError(.badURL)
    }
    let payload = [
      "backupMethod": withMethod.rawValue,
      "cipherText": cipherText
    ]

    struct ResponseType: Decodable {
      let message: String?
    }

    let request = PortalAPIRequest.custodian(url: url, method: .post, payload: payload)
    let result = try await requests.execute(request: request, mappingInResponse: ResponseType.self)
    try await storageCallback()

    return result.message ?? ""
  }

  public func deleteKeychain() async {
    do {
      guard let portal else {
        self.logger.error("ViewController.deleteKeychain() - Portal not initialized. Please call registerPortal().")
        throw PortalExampleAppError.portalNotInitialized()
      }

      try await portal.deleteShares()
      try portal.deleteAddress()
      try portal.deleteSigningShare()
      self.showStatusView(message: "\(self.successStatus) Deleted keychain data")
      self.logger.debug("ViewController.deleteKeychain() - ✅ Deleted keychain data")
    } catch {
      self.showStatusView(message: "\(self.failureStatus) Error deleting keychain data: \(error)")
      self.logger.error("ViewController.deleteKeychain() - ❌ Error deleting keychain data: \(error)")
    }
  }

  public func eject(_ withBackupMethod: BackupMethods) async throws -> String {
    // Eject needs material only a custodian holds — the org share and `prepare-eject`, both
    // addressed by an `exchangeUserId` the demo custodian issued against its own API key. A Client
    // Auth session can obtain neither, so eject is the one operation here that is custodian-only.
    guard canEjectWallet(resolveCredentialSource(clientAuthSession: ClientAuthCoordinator.shared.session, user: self.user)) else {
      self.logger.error("ViewController.eject() - ❌ Eject is unavailable for the current credential.")
      throw PortalExampleAppError.ejectUnavailableForSession()
    }
    guard let portal else {
      self.logger.error("ViewController.eject() - ❌ Portal not initialized. Please call registerPortal().")
      throw PortalExampleAppError.portalNotInitialized()
    }
    guard let user else {
      self.logger.error("ViewController.eject() - ❌ User not logged in.")
      throw PortalExampleAppError.userNotLoggedIn()
    }
    guard let config else {
      self.logger.error("ViewController.eject() - ❌ Application configuration not set.")
      throw PortalExampleAppError.configurationNotSet()
    }

    var cipherText: String?
    var organizationShare: String?

    guard let client = try await portal.client else {
      throw PortalExampleAppError.clientInformationUnavailable("No client found.")
    }

    let backupWithPortal = client.environment?.backupWithPortalEnabled ?? false

    if !backupWithPortal {
      guard let cipherTextUrl = URL(
        string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/cipher-text/fetch?backupMethod=\(withBackupMethod.rawValue)"
      ) else {
        throw URLError(.badURL)
      }

      let cipherTextRequest = PortalAPIRequest.custodian(url: cipherTextUrl)
      let cipherTextResponse = try await requests.execute(request: cipherTextRequest, mappingInResponse: CipherTextResult.self)
      cipherText = cipherTextResponse.cipherText

      guard let organizationBackupShareUrl = URL(
        string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/org-share/fetch?backupMethod=\(withBackupMethod.rawValue)-SECP256K1"
      ) else {
        throw URLError(.badURL)
      }

      let organizationBackupShareRequest = PortalAPIRequest.custodian(url: organizationBackupShareUrl)
      let organizationBackupShareResponse = try await requests.execute(request: organizationBackupShareRequest, mappingInResponse: OrgShareResult.self)

      organizationShare = organizationBackupShareResponse.orgShare
    } else {
      var walletId: String? = nil

      for wallet in client.wallets {
        if wallet.curve == .SECP256K1 {
          for backupSharePair in wallet.backupSharePairs {
            if backupSharePair.status == .completed, backupSharePair.backupMethod == withBackupMethod {
              walletId = wallet.id
              break
            }
          }
        }
      }

      guard let walletId else {
        throw PortalExampleAppError.clientInformationUnavailable("Could not find Ethereum backup share for backup method.")
      }

      guard let prepareEjectUrl = URL(string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/prepare-eject") else {
        throw URLError(.badURL)
      }

      let prepareEjectRequest = PortalAPIRequest.custodian(url: prepareEjectUrl, method: .post, payload: ["walletId": walletId])
      let prepareEjectResponse = try await requests.execute(request: prepareEjectRequest, mappingInResponse: String.self)

      print("Ethereum Wallet ejectable until \(prepareEjectResponse)")
    }

    let privateKey = try await portal.eject(
      withBackupMethod,
      withCipherText: cipherText,
      andOrganizationBackupShare: organizationShare
    )

    return privateKey
  }

  public func ejectAll(_ withBackupMethod: BackupMethods) async throws -> [PortalNamespace: String] {
    // See `eject()`: custodian-only, for the same reason.
    guard canEjectWallet(resolveCredentialSource(clientAuthSession: ClientAuthCoordinator.shared.session, user: self.user)) else {
      self.logger.error("ViewController.ejectAll() - ❌ Eject is unavailable for the current credential.")
      throw PortalExampleAppError.ejectUnavailableForSession()
    }
    guard let portal else {
      self.logger.error("ViewController.eject() - ❌ Portal not initialized. Please call registerPortal().")
      throw PortalExampleAppError.portalNotInitialized()
    }
    guard let user else {
      self.logger.error("ViewController.eject() - ❌ User not logged in.")
      throw PortalExampleAppError.userNotLoggedIn()
    }
    guard let config else {
      self.logger.error("ViewController.eject() - ❌ Application configuration not set.")
      throw PortalExampleAppError.configurationNotSet()
    }

    var cipherText: String?
    var organizationShare: String?
    var organizationSolanaShare: String? = nil

    guard let client = try await portal.client else {
      throw PortalExampleAppError.clientInformationUnavailable("No client found.")
    }

    let backupWithPortal = client.environment?.backupWithPortalEnabled ?? false

    if !backupWithPortal {
      guard let cipherTextUrl = URL(
        string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/cipher-text/fetch?backupMethod=\(withBackupMethod.rawValue)"
      ) else {
        throw URLError(.badURL)
      }

      let cipherTextRequest = PortalAPIRequest.custodian(url: cipherTextUrl)
      let cipherTextResponse = try await requests.execute(request: cipherTextRequest, mappingInResponse: CipherTextResult.self)

      cipherText = cipherTextResponse.cipherText

      guard let organizationBackupShareUrl = URL(
        string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/org-share/fetch?backupMethod=\(withBackupMethod.rawValue)-SECP256K1"
      ) else {
        throw URLError(.badURL)
      }
      let organizationBackupShareRequest = PortalAPIRequest.custodian(url: organizationBackupShareUrl)
      let organizationBackupShareResponse = try await requests.execute(request: organizationBackupShareRequest, mappingInResponse: OrgShareResult.self)

      organizationShare = organizationBackupShareResponse.orgShare

      guard let organizationSolanaBackupShareUrl = URL(
        string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/org-share/fetch?backupMethod=\(withBackupMethod.rawValue)-ED25519"
      ) else {
        throw URLError(.badURL)
      }
      let organizationSolanaBackupShareRequest = PortalAPIRequest.custodian(url: organizationSolanaBackupShareUrl)
      let organizationSolanaBackupShareResponse = try? await requests.execute(request: organizationSolanaBackupShareRequest, mappingInResponse: OrgShareResult.self)
      if let organizationSolanaBackupShareResponse {
        organizationSolanaShare = organizationSolanaBackupShareResponse.orgShare
      }
    } else {
      var walletId: String?
      var walletIdEd25519: String? = nil

      for wallet in client.wallets {
        if wallet.curve == .SECP256K1 {
          for backupSharePair in wallet.backupSharePairs {
            if backupSharePair.status == .completed, backupSharePair.backupMethod == withBackupMethod {
              walletId = wallet.id
              break
            }
          }
        } else if wallet.curve == .ED25519 {
          for backupSharePair in wallet.backupSharePairs {
            if backupSharePair.status == .completed, backupSharePair.backupMethod == withBackupMethod {
              walletIdEd25519 = wallet.id
              break
            }
          }
        }
      }

      guard let walletId else {
        throw PortalExampleAppError.clientInformationUnavailable("Could not find Ethereum backup share for backup method.")
      }

      guard let prepareEjectUrl = URL(string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/prepare-eject") else {
        throw URLError(.badURL)
      }
      let prepareEjectRequest = PortalAPIRequest.custodian(url: prepareEjectUrl, method: .post, payload: ["walletId": walletId])
      let prepareEjectResponse = try await requests.execute(request: prepareEjectRequest, mappingInResponse: String.self)

      print("Ethereum Wallet ejectable until \(prepareEjectResponse)")

      if let walletIdEd25519 {
        let prepareEjectEd25519Request = PortalAPIRequest.custodian(url: prepareEjectUrl, method: .post, payload: ["walletId": walletIdEd25519])
        let prepareEjectResponseEd25519 = try await requests.execute(request: prepareEjectEd25519Request, mappingInResponse: String.self)

        print("Solana Wallet ejectable until \(prepareEjectResponseEd25519)")
      }
    }

    let privateKey = try await portal.ejectPrivateKeys(
      withBackupMethod,
      withCipherText: cipherText,
      andOrganizationBackupShare: organizationShare,
      andOrganizationSolanaBackupShare: organizationSolanaShare
    )

    return privateKey
  }

  public func generate() async throws -> PortalCreateWalletResponse {
    guard let portal else {
      self.logger.error("PortalWrapper.generate() - Portal not initialized. Please call registerPortal().")
      throw PortalExampleAppError.portalNotInitialized()
    }

    return try await portal.createWallet(usingProgressCallback: nil)
  }

  public func generateSolana() async throws -> String {
    guard let portal else {
      self.logger.error("PortalWrapper.generateSolana() - Portal not initialized. Please call registerPortal().")
      throw PortalExampleAppError.portalNotInitialized()
    }

    return try await portal.createSolanaWallet(usingProgressCallback: nil)
  }

  func getBalances() async throws -> [FetchedBalance] {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    let chainId = "eip155:10143"
    let balances = try await portal.getBalances(chainId)

    return balances
  }

  func getAssets(for chainId: String) async throws -> AssetsResponse {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    let assets = try await portal.getAssets(chainId)

    return assets
  }

  public func getGasPrice(_ chainId: String) async throws {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }

    let gasPriceResponse = try await portal.request(chainId, withMethod: .eth_gasPrice, andParams: [])

    print("Gas price response: \(gasPriceResponse)")

    //    return gasPriceResponse.result
  }

  public func testSolGetTransaction(_ chainId: String = "solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1") async throws {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }

    let result = try await portal.request(chainId, withMethod: .sol_getTransaction, andParams: ["2smd9TtRShhQAQneoeQ2Ezbu62wQ5Jrg4atzW7kU8E98cigDEt5UVv18QRpcGVtinoiH5muMuDj3Ay3veJhF5a1b"])

    print("sol_getTransaction response: \(result)")
  }

  func buildEip155Transaction(chainId: String = "eip155:10143", params: BuildTransactionParam) async throws -> BuildEip115TransactionResponse {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    return try await portal.buildEip155Transaction(chainId: chainId, params: params)
  }

  func buildSolanaTransaction(chainId: String = "solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1", params: BuildTransactionParam) async throws -> BuildSolanaTransactionResponse {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    return try await portal.buildSolanaTransaction(chainId: chainId, params: params)
  }

  public func getNftAssets(_ chainId: String) async throws -> [NftAsset] {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    return try await portal.getNftAssets(chainId)
  }

  public func getWalletCapabilities() async throws -> WalletCapabilitiesResponse {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    return try await portal.getWalletCapabilities()
  }

  public func getShareMetadata() async throws -> [FetchedSharePair] {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    let backupShares = try await portal.getBackupShares(nil)
    self.logger.info("ViewController.getShareMetadata() - ✅ Successfully fetched backup shares.")

    let signingShares = try await portal.getSigningShares(nil)
    self.logger.info("ViewController.getShareMetadata() - ✅ Successfully fetched signing shares.")

    let shares = backupShares + signingShares
    return shares
  }

  public func getTransactions(_ chainId: String) async throws -> [FetchedTransaction] {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    return try await portal.getTransactions(chainId, limit: nil, offset: nil, order: nil)
  }

  public func getTransactionDetails(chain: String, signature: String) async throws -> GetTransactionDetailsResponse {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    return try await portal.getTransactionDetails(chain: chain, signature: signature)
  }

  public func recover(_ userId: String, withBackupMethod: BackupMethods) async throws -> PortalRecoverWalletResponse {
    guard let portal else {
      self.logger.error("ViewController.recover() - Portal not initialized. Please call registerPortal().")
      throw PortalExampleAppError.portalNotInitialized()
    }
    guard let config else {
      self.logger.error("ViewController.recover() - Application configuration not set.")
      throw PortalExampleAppError.configurationNotSet()
    }

    var cipherText: String? = nil

    guard let client = try await portal.client else {
      throw PortalExampleAppError.clientInformationUnavailable("Could not fetch client.")
    }

    // Resolved before `recoverWallet`, so a credential with no custodian store refuses here rather
    // than fetching `/mobile//cipher-text/fetch` — a path that resolves to a different route
    // entirely and returns something that is not this user's ciphertext.
    let storage = try resolveBackupShareStorage(
      exchangeUserId: userId,
      isBackupWithPortalEnabled: client.environment?.backupWithPortalEnabled ?? false,
      isBuiltWithBackupWithPortal: Settings.shared.isBuiltWithBackupWithPortal
    )

    if let path = custodianCipherTextFetchPath(for: storage, backupMethod: withBackupMethod) {
      guard let url = URL(string: "\(config.custodianServerUrl)\(path)") else {
        throw URLError(.badURL)
      }
      let request = PortalAPIRequest.custodian(url: url)
      let response = try await requests.execute(request: request, mappingInResponse: CipherTextResult.self)
      cipherText = response.cipherText
    }

    return try await portal.recoverWallet(withBackupMethod, withCipherText: cipherText) { status in
      self.logger.debug("ViewController.recover() - Recover progress callback with status: \(status.status.rawValue), \(status.done)")
    }
  }

  public func sendTransaction() async throws -> String {
    guard let portal else {
      self.logger.error("ViewController.sendTransaction() - ❌ Portal not initialized.")
      throw PortalExampleAppError.portalNotInitialized()
    }
    let chainId = "eip155:10143"

    let transactionParam = BuildTransactionParam(
      to: self.sendAddress?.text ?? "",
      token: "NATIVE",
      amount: "0.0001"
    )

    // Build the transaction using Portal
    let transactionResponse = try await portal.buildEip155Transaction(chainId: chainId, params: transactionParam)

    let sendTransactionResponse = try await portal.request(chainId, withMethod: .eth_sendTransaction, andParams: [transactionResponse.transaction])

    guard let transactionHash = sendTransactionResponse.result as? String else {
      throw PortalExampleAppError.invalidResponseTypeForRequest()
    }

    print("✅ Transaction hash: \(transactionHash)")

    return transactionHash
  }

  public func simulateTransaction(_ chainId: String, transaction: Any) async throws -> SimulatedTransaction {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }

    return try await portal.simulateTransaction(chainId, from: transaction)
  }

  public func evaluateTransaction(
    chainId: String,
    transaction: EvaluateTransactionParam,
    operationType: EvaluateTransactionOperationType? = nil
  ) async throws -> BlockaidValidateTrxRes {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }

    return try await portal.evaluateTransaction(chainId: chainId, transaction: transaction, operationType: operationType)
  }

  public func testProviderRequest(
    _ method: PortalRequestMethod,
    params: [Any]
  ) async throws -> Bool {
    do {
      guard let portal = self.portal else {
        throw PortalExampleAppError.portalNotInitialized()
      }
      self.logger.info("ViewController.testProviderRequest() - Testing `\(method.rawValue)`...")

      let chainId = "eip155:10143"
      let response = try await portal.request(chainId, withMethod: method, andParams: params)

      let result = response.result

      if signerMethods.contains(method.rawValue) {
        if let signature = result as? String {
          self.logger.info("ViewController.testProviderRequest() - ✅ Signature for \(method.rawValue): \(signature)")
          return true
        } else {
          self.logger.error("ViewController.testProviderRequest() - ❌ No signature found for method: \(method.rawValue)")
          return false
        }
      } else {
        guard let rpcResponse = response.result as? PortalProviderRpcResponse else {
          self.logger.error("ViewController.testProviderRequest() - ❌ Error testing provider `\(method.rawValue)` request: No RPC Response available.")
          return false
        }

        self.logger.info("ViewController.testProviderRequest() - ✅ RPC response for `\(method.rawValue)`: \(String(describing: rpcResponse.result))")
        return true
      }
    } catch {
      self.logger.error("ViewController.testProviderRequest() - ❌ Error executing `\(method.rawValue)` request: \(error)")
      return false
    }
  }

  public func testOtherRequests() async throws {
    let chainId = "eip155:10143"

    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    guard let address = await portal.getAddress(chainId) else {
      throw PortalExampleAppError.addressNotFound()
    }

    let otherRequests = [
      ProviderRequest(method: .eth_accounts, params: []),
      ProviderRequest(method: .eth_requestAccounts, params: []),
      ProviderRequest(method: .eth_blockNumber, params: []),
      ProviderRequest(method: .eth_gasPrice, params: []),
      ProviderRequest(method: .eth_getBalance, params: [address, "latest"]),
      ProviderRequest(method: .eth_getBlockByHash, params: ["0xdc0818cf78f21a8e70579cb46a43643f78291264dda342ae31049421c82d21ae", false]),
      ProviderRequest(method: .eth_getBlockTransactionCountByNumber, params: ["latest"]),
      ProviderRequest(method: .eth_getCode, params: [address, "latest"]),
      ProviderRequest(method: .eth_getTransactionByHash, params: ["0x88df016429689c079f3b2f6ad39fa052532c56795b733da78a91ebe6a713944b"]),
      ProviderRequest(method: .eth_getTransactionCount, params: [address, "latest"]),
      ProviderRequest(method: .eth_getTransactionReceipt, params: ["0x88df016429689c079f3b2f6ad39fa052532c56795b733da78a91ebe6a713944b"]),
      ProviderRequest(method: .eth_getUncleByBlockHashAndIndex, params: ["0xc6ef2fc5426d6ad6fd9e2a26abeab0aa2411b7ab17f30a99d3cb96aed1d1055b", "0x0"]),
      ProviderRequest(method: .eth_getUncleCountByBlockHash, params: ["0xc6ef2fc5426d6ad6fd9e2a26abeab0aa2411b7ab17f30a99d3cb96aed1d1055b"]),
      ProviderRequest(method: .eth_getUncleCountByBlockNumber, params: ["latest"]),
      ProviderRequest(method: .net_version, params: []),
      ProviderRequest(method: .eth_newBlockFilter, params: []),
      ProviderRequest(method: .eth_newPendingTransactionFilter, params: []),
      ProviderRequest(method: .eth_protocolVersion, params: []),
      ProviderRequest(method: .eth_sendRawTransaction, params: ["0xd46e8dd67c5d32be8d46e8dd67c5d32be8058bb8eb970870f072445675058bb8eb970870f072445675"]),
      ProviderRequest(method: .web3_clientVersion, params: []),
      ProviderRequest(method: .web3_sha3, params: ["0x68656c6c6f20776f726c64"]),
      ProviderRequest(method: .eth_getStorageAt, params: [address, "0x0", "latest"])
    ]

    for request in otherRequests {
      _ = try await self.testProviderRequest(request.method, params: request.params)
    }
  }

  public func testSignerRequests() async throws {
    let chainId = "eip155:10143"

    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    guard let address = await portal.getAddress(chainId) else {
      throw PortalExampleAppError.addressNotFound()
    }

    let toAddress = "0x4cd042bba0da4b3f37ea36e8a2737dce2ed70db7"
    let fakeTransaction = [
      "data": "0xd46e8dd67c5d32be8d46e8dd67c5d32be8058bb8eb970870f072445675058bb8eb970870f072445675",
      "from": address,
      "to": toAddress,
      "value": "0x9184e72a"
    ]

    let signerRequests = [
      ProviderRequest(method: .eth_sign, params: [address, "0xdeadbeaf"]),
      ProviderRequest(method: .personal_sign, params: ["0xdeadbeaf", address]),
      ProviderRequest(method: .eth_signTransaction, params: [fakeTransaction])
    ]

    for request in signerRequests {
      _ = try await self.testProviderRequest(request.method, params: request.params)
    }
  }

  public func testTransactionRequests() async throws {
    let chainId = "eip155:10143"
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }
    guard let address = await portal.getAddress(chainId) else {
      throw PortalExampleAppError.addressNotFound()
    }

    let toAddress = "0x4cd042bba0da4b3f37ea36e8a2737dce2ed70db7"
    let fakeTransaction = [
      "data": "0xd46e8dd67c5d32be8d46e8dd67c5d32be8058bb8eb970870f072445675058bb8eb970870f072445675",
      "from": address,
      "to": toAddress,
      "value": "0x9184e72a"
    ]
    let requests = [
      ProviderRequest(method: .eth_call, params: [fakeTransaction]),
      ProviderRequest(method: .eth_estimateGas, params: [fakeTransaction]),
      ProviderRequest(method: .eth_sendTransaction, params: [fakeTransaction]),
      ProviderRequest(method: .eth_signTransaction, params: [fakeTransaction])
    ]

    for request in requests {
      _ = try await self.testProviderRequest(request.method, params: request.params)
    }
  }

  public func testWalletRequests() async throws {
    print("\nTesting Wallet Methods:\n")
    let walletRequests = [
      // https://docs.metamask.io/guide/rpc-api.html#wallet-addethereumchain
      ProviderRequest(method: .wallet_addEthereumChain, params: []),
      // https://docs.metamask.io/guide/rpc-api.html#wallet-getpermissions
      ProviderRequest(method: .wallet_getPermissions, params: []),
      // https://docs.metamask.io/guide/rpc-api.html#wallet-registeronboarding
      ProviderRequest(method: .wallet_registerOnboarding, params: []),
      // https://docs.metamask.io/guide/rpc-api.html#wallet-requestpermissions
      ProviderRequest(method: .wallet_requestPermissions, params: []),
      // https://docs.metamask.io/guide/rpc-api.html#wallet-switchethereumchain
      ProviderRequest(method: .wallet_switchEthereumChain, params: []),
      // https://docs.metamask.io/guide/rpc-api.html#wallet-watchasset
      ProviderRequest(method: .wallet_watchAsset, params: [])
    ]

    for request in walletRequests {
      _ = try await self.testProviderRequest(request.method, params: request.params)
    }
  }

  /***********************************************
   * Custodian functions
   ***********************************************/

  public func signIn(_ username: String) async throws -> UserResult {
    do {
      guard let config = self.config else {
        throw PortalExampleAppError.configurationNotSet()
      }
      if let url = URL(string: "\(config.custodianServerUrl)/mobile/login") {
        let payload = ["username": username]

        let request = PortalAPIRequest.custodian(url: url, method: .post, payload: payload)
        let user = try await requests.execute(request: request, mappingInResponse: UserResult.self)

        self.user = user
        return user
      }

      throw URLError(.badURL)
    } catch {
      self.logger.error("ViewController.signIn() - Unable to sign in: \(error)")
      throw error
    }
  }

  public func signUp(_ username: String, isAccountAbstracted: Bool? = nil) async throws -> UserResult {
    do {
      guard let config = self.config else {
        throw PortalExampleAppError.configurationNotSet()
      }
      if let url = URL(string: "\(config.custodianServerUrl)/mobile/signup") {
        var payload: [String: AnyCodable] = ["username": AnyCodable(username)]
        if isAccountAbstracted ?? false {
          payload["isAccountAbstracted"] = AnyCodable(true)
        }

        let request = PortalAPIRequest.custodian(url: url, method: .post, payload: payload)
        let user = try await requests.execute(request: request, mappingInResponse: UserResult.self)

        self.user = user
        return user
      }

      throw URLError(.badURL)
    } catch {
      self.logger.error("ViewController.signUp() - Unable to sign up: \(error)")
      throw error
    }
  }

  /***********************************************
   * Setup functions
   ***********************************************/

  public func parseETHBalanceHex(hex: String) -> String {
    let hexString = hex.replacingOccurrences(of: "0x", with: "")
    guard let hexInt = Int(hexString, radix: 16) else {
      print("Unable to parse ETH balance hex")
      return ""
    }
    let ethBalance = Double(hexInt) / 1_000_000_000_000_000_000
    return String(ethBalance)
  }

  public func prepareUIComponents() {
    // Set up UI Components
    var totalHeight: CGFloat = 0

    // Add up the height of all subviews
    for subview in self.scrollView.subviews {
      totalHeight += subview.frame.size.height + 5
      // Consider adding any vertical spacing between subviews if applicable
    }

    self.scrollView.contentSize = CGSize(width: self.scrollView.frame.size.width, height: totalHeight)

    self.scrollView.showsVerticalScrollIndicator = true
    self.scrollView.showsHorizontalScrollIndicator = false
    self.username?.delegate = self
    self.sendAddress?.delegate = self
    self.url?.delegate = self

    // Initialize the activity indicator
    self.activityIndicator = UIActivityIndicatorView(style: .large) // or .medium based on your preference
    self.activityIndicator.hidesWhenStopped = true
    self.activityIndicator.color = .systemBlue
    view.addSubview(self.activityIndicator)
    self.activityIndicator.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      self.activityIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      self.activityIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
    ])

    // Initialize the overlay view
    self.overlayView = UIView()
    self.overlayView.backgroundColor = UIColor.black.withAlphaComponent(0.25) // Semi-transparent black
    self.overlayView.frame = self.view.bounds
    self.overlayView.isHidden = true

    view.addSubview(self.overlayView)
    view.bringSubviewToFront(self.activityIndicator)
  }

  public func populateEthBalance() async throws {
    guard let portal else {
      throw PortalExampleAppError.portalNotInitialized()
    }

    let chainId = "eip155:10143"
    guard let address = await portal.getAddress(chainId) else {
      throw PortalExampleAppError.addressNotFound()
    }

    let balanceResponse = try await portal.request(chainId, withMethod: .eth_getBalance, andParams: [address, "latest"])
    guard let balance = balanceResponse.result as? PortalProviderRpcResponse else {
      throw PortalExampleAppError.invalidResponseTypeForRequest()
    }

    if let balanceHex = balance.result {
      let balance = self.parseETHBalanceHex(hex: balanceHex)
      DispatchQueue.main.async {
        self.ethBalanceInformation?.text = "ETH Balance: \(balance) ETH"
      }
    }
  }

  /// Builds the screen's `Portal` from whatever credential the screen holds right now: the adopted
  /// Client Auth session if there is one, else the custodian user's Client API Key.
  ///
  /// Reading the global here is deliberate — this is the settings-toggle and custodian sign-in
  /// path, where "the current credential" is the only sensible input. Client Auth adoption does
  /// **not** come through here: it knows which session it is adopting and hands it to
  /// `registerPortal(credentialSource:)`, because two adoptions landing in one main-thread turn
  /// would otherwise both read the later session and build the earlier user's Portal with the
  /// later user's credential.
  public func registerPortal() async throws -> Portal {
    // Fires in exactly the case the old `guard let user` did — no user and no session — so the
    // custodian path is unchanged, while a Client Auth session now wins the branch.
    guard let credentialSource = resolveCredentialSource(
      clientAuthSession: ClientAuthCoordinator.shared.session,
      user: self.user
    ) else {
      throw PortalExampleAppError.userNotLoggedIn()
    }

    return try await self.registerPortal(credentialSource: credentialSource)
  }

  /// Builds the screen's `Portal` from `credentialSource` and installs it as `self.portal`.
  ///
  /// Takes the credential explicitly instead of rereading `ClientAuthCoordinator.shared.session`,
  /// so a caller holding a specific session gets a Portal for *that* session even if the global has
  /// moved on by the time the call runs.
  func registerPortal(credentialSource: PortalCredentialSource) async throws -> Portal {
    do {
      guard let config = self.config else {
        throw PortalExampleAppError.configurationNotSet()
      }

      // Environment and hosts only. The whole `ApplicationConfiguration` used to be dumped here
      // with `privacy: .public`, which wrote the Alchemy key and the PortalEx custodian API key
      // unredacted into the persistent unified log.
      self.logger.info(
        "ViewController.registerPortal() - Registering portal for environment \(Settings.shared.portalConfig.environment.rawValue), apiHost: \(config.apiUrl), mpcHost: \(config.mpcUrl), enclaveMPCHost: \(config.enclaveMPCHost), custodianServerUrl: \(config.custodianServerUrl)"
      )

      let featureFlags = FeatureFlags(
        isMultiBackupEnabled: true,
        useEnclaveMPCApi: Settings.shared.useEnclaveMPC,
        usePresignatures: Settings.shared.usePresignatures,
        usePreGeneratedWallet: Settings.shared.usePreGeneratedWallet
      )

      // The two arms differ only in the credential — every other argument is identical, so the
      // branch is verifiable by reading it.
      let portal: Portal
      switch credentialSource {
      case let .session(session):
        portal = try Portal(
          credentials: session,
          featureFlags: featureFlags,
          apiHost: config.apiUrl,
          mpcHost: config.mpcUrl,
          enclaveMPCHost: config.enclaveMPCHost
        )
      case let .apiKey(apiKey):
        portal = try Portal(
          apiKey,
          featureFlags: featureFlags,
          apiHost: config.apiUrl,
          mpcHost: config.mpcUrl,
          enclaveMPCHost: config.enclaveMPCHost
        )
      }

      // Cancelled first: this method runs again on every settings toggle and each run builds a new
      // Portal, so without this every toggle would leave another live listener (and the Portal it
      // captures) behind. Subscribed immediately after construction because `Portal.init` fires two
      // eager `GET /clients/me` calls, which is where a dead restored session first surfaces.
      ClientAuthCoordinator.shared.sessionInvalidatedHandle?.cancel()
      ClientAuthCoordinator.shared.sessionInvalidatedHandle = portal.onSessionInvalidated { [weak self, weak portal] in
        // Only a rejection of the credential the screen still holds may sign it out. The SDK already
        // suppresses a delivery whose handle was cancelled, even one queued before the cancel; this
        // guard covers the same case from the screen's side, so a rejection of a session the screen
        // has since moved past can never clear the newcomer's persisted session. A Portal rebuilt for
        // the *same* session (a settings toggle) still passes: that session is the one rejected.
        guard let self, let portal, self.portal?.credentials === portal.credentials else {
          return
        }
        self.handleSessionInvalidated()
      }

      portal.setLogLevel(.debug)
      try portal.setGDriveConfiguration(clientId: config.googleClientId, backupOption: .appDataFolder)
      try portal.setGDriveView(self)
      // `viewDidAppear` re-applies this: the window is nil on the launch path, and a force unwrap
      // here used to crash the app when a restore beat the first layout.
      if let window = view.window {
        try portal.setPasskeyAuthenticationAnchor(window)
      }
      try portal.setPasskeyConfiguration(relyingParty: config.relyingParty, webAuthnHost: config.webAuthnHost)

      // Register Firebase backup method
      portal.registerBackupMethod(.Firebase, withStorage: FirebaseStorage(
        getToken: {
          try await Auth.auth().currentUser?.getIDToken(forcingRefresh: true)
        },
        tbsHost: config.webAuthnHost
      ))

      // Register Auth0 backup method. The token comes from Auth0Session, which the
      // Auth0AuthViewController populates after an Auth0 Web Auth sign-in.
      portal.registerBackupMethod(.Auth0, withStorage: Auth0Storage(
        getToken: {
          return try await Auth0Session.shared.freshIdToken()
        },
        tbsHost: config.webAuthnHost
      ))

      // Never the credential itself: a Client API Key and a client session token are equally
      // sensitive, and the unified log is persistent and readable off-device.
      switch credentialSource {
      case let .session(session):
        self.logger.info("ViewController.registerPortal() - Credential: Client Auth session, endUserId: \(session.endUserId)")
      case .apiKey:
        self.logger.info("ViewController.registerPortal() - Credential: Client API Key, clientId: \(self.user?.clientId ?? "unknown"), username: \(self.user?.username ?? "unknown")")
      }

      portal.on(event: Events.PortalSigningRequested, callback: { [weak portal] data in
        portal?.emit(Events.PortalSigningApproved, data: data)
      })

      portal.on(event: Events.PortalSignatureReceived) { (data: Any) in
        let result = data as! RequestCompletionResult

        let debugMessage = "ViewController.registerPortal() - Recived signature: \(result)"
        self.logger.log(level: .debug, "\(debugMessage, privacy: .public)")
      }

      self.logger.debug("ViewController.registerPortal() - ✅ Portal initialized")

      self.portal = portal

      return portal
    } catch {
      print("❌ Error registering portal:", error)
      throw error
    }
  }

  // Call this function whenever you want to prompt the user for a PIN
  public func requestPassword() async -> String? {
    let password = await withCheckedContinuation { continuation in
      let alertController = UIAlertController(title: "Enter Password", message: nil, preferredStyle: .alert)

      // Add text field for PIN input
      alertController.addTextField { textField in
        textField.placeholder = "PASSWORD"
        textField.isSecureTextEntry = true
        textField.keyboardType = .numberPad
      }

      // Submit action
      let submitAction = UIAlertAction(title: "Submit", style: .default) { _ in
        let password = alertController.textFields?.first?.text
        continuation.resume(returning: password)
      }
      alertController.addAction(submitAction)

      // Cancel action
      let cancelAction = UIAlertAction(title: "Cancel", style: .cancel) { _ in
        continuation.resume(returning: nil)
      }
      alertController.addAction(cancelAction)

      // Present the alert controller
      self.present(alertController, animated: true, completion: nil)
    }

    return password
  }

  func startLoading() {
    // Resign the focused text field first: re-enabling interaction in stopLoading() would hand it
    // first responder back, and UIKit scrolls the screen up to show it.
    view.endEditing(true)
    self.overlayView.isHidden = false
    self.activityIndicator.startAnimating()
    // Disable user interaction while loading
    view.isUserInteractionEnabled = false
  }

  func stopLoading() {
    self.overlayView.isHidden = true
    self.activityIndicator.stopAnimating()
    // Re-enable user interaction when loading is finished
    view.isUserInteractionEnabled = true
  }

  private func updateAddressDisplay() async {
    var addresses: [WalletAddress] = []

    // Get client from portal
    guard let client = try? await self.portal?.client else {
      DispatchQueue.main.async {
        self.addressInformation?.text = "N/A"
        self.stopRefreshBalanceTimer()
      }
      return
    }

    // Get addresses from client metadata namespaces
    if let eip155Address = client.metadata.namespaces.eip155?.address, !eip155Address.isEmpty {
      addresses.append(WalletAddress(type: "EIP-155", address: eip155Address, namespace: .eip155))
    }

    if let solanaAddress = client.metadata.namespaces.solana?.address, !solanaAddress.isEmpty {
      addresses.append(WalletAddress(type: "Solana", address: solanaAddress, namespace: .solana))
    }

    if let stellarAddress = client.metadata.namespaces.stellar?.address, !stellarAddress.isEmpty {
      addresses.append(WalletAddress(type: "Stellar", address: stellarAddress, namespace: .stellar))
    }

    if let tronAddress = client.metadata.namespaces.tron?.address, !tronAddress.isEmpty {
      addresses.append(WalletAddress(type: "Tron", address: tronAddress, namespace: .tron))
    }

    if let xrplAddress = client.metadata.namespaces.xrpl?.address, !xrplAddress.isEmpty {
      addresses.append(WalletAddress(type: "XRPL", address: xrplAddress, namespace: .xrpl))
    }

    // Handle Bitcoin p2wpkh addresses (both mainnet and testnet)
    if let bitcoinInfo = client.metadata.namespaces.bip122?.bitcoin?.p2wpkh {
      // Add testnet address
      addresses.append(WalletAddress(type: "PW2PKH Testnet", address: bitcoinInfo.testnet, namespace: .bip122))

      // Add mainnet address
      addresses.append(WalletAddress(type: "PW2PKH Mainnet", address: bitcoinInfo.mainnet, namespace: .bip122))
    }

    DispatchQueue.main.async {
      if addresses.isEmpty {
        self.addressInformation?.text = "N/A"
        self.stopRefreshBalanceTimer()
      } else {
        self.logger.info("Portal client addresses:\n\(addresses)")
        let attributedText = self.createAddressesAttributedText(for: addresses)
        self.addressInformation?.attributedText = attributedText

        self.currentAddresses = addresses
        self.startRefreshBalanceTimer()
      }
    }
  }

  private func createAddressesAttributedText(for addresses: [WalletAddress]) -> NSAttributedString {
    let attributedString = NSMutableAttributedString()

    for (index, walletAddress) in addresses.enumerated() {
      // Create bold text for the key
      let boldKey = NSAttributedString(
        string: "\(walletAddress.type):\n",
        attributes: [
          .font: UIFont.boldSystemFont(ofSize: 8),
          .foregroundColor: UIColor.label
        ]
      )

      // Create regular text for the address
      let regularAddress = NSAttributedString(
        string: walletAddress.address,
        attributes: [
          .font: UIFont.systemFont(ofSize: 12),
          .foregroundColor: UIColor.secondaryLabel
        ]
      )

      // Append to main string
      attributedString.append(boldKey)
      attributedString.append(regularAddress)

      // Add newline if not the last item
      if index < addresses.count - 1 {
        attributedString.append(NSAttributedString(string: "\n\n"))
      }
    }

    return attributedString
  }

  /// Internal, not private: `ViewController+ClientAuth.swift` refreshes the screen after adoption.
  func updateUIComponents() {
    DispatchQueue.main.async {
      Task {
        do {
          await self.updateAddressDisplay()

          let availableRecoveryMethods = try await self.portal?.availableRecoveryMethods(nil) ?? []
          let walletExists = try await self.portal?.doesWalletExist(nil) ?? false
          let solanaWalletExists = try await self.portal?.doesWalletExist("solana") ?? false
          var isWalletOnDevice = false
          do {
            isWalletOnDevice = try await self.portal?.isWalletOnDevice(nil) ?? false
          } catch {
            self.logger.error("ViewController.UpdateUIComponents() - ❌ portal.isWalletOnDevice() failed with: \(error)")
          }

          do {
            let isWalletBackedUp = try await self.portal?.isWalletBackedUp(nil)
            if isWalletBackedUp ?? false {
              print("isWalletBackedUp: Wallet is backed up already: \(String(describing: isWalletBackedUp))")
            } else {
              print("isWalletBackedUp: Wallet is not backed up.")
            }
          } catch {
            print("❌ Unable to check if wallet is backed up: \(error)")
          }

          do {
            let isWalletRecoverable = try await self.portal?.isWalletRecoverable(nil)
            if isWalletRecoverable ?? false {
              print("isWalletRecoverable: Wallet is recoverable up already: \(String(describing: isWalletRecoverable))")
            } else {
              print("isWalletRecoverable: Wallet is not recoverable.")
            }
          } catch {
            print("❌ Unable to check if wallet is recoverable : \(error)")
          }

          let username = self.username?.text ?? ""

          // Auth buttons. Resolved from the same two inputs `registerPortal()` reads, so what the
          // screen offers and what Portal was built from can never disagree. Note the custodian
          // controls key on a non-blank `clientApiKey`, not on `user != nil`: Client Auth adoption
          // synthesizes a blank-key user, and offering "Sign Out" for it would name a login that
          // never happened.
          let clientAuthSession = ClientAuthCoordinator.shared.session
          let authUiState = resolveAuthUiState(clientAuthSession: clientAuthSession, user: self.user)
          self.logoutButton?.isEnabled = authUiState.canSignOutCustodian
          self.logoutButton?.isHidden = !authUiState.canSignOutCustodian
          self.signInButton?.isEnabled = authUiState.canSignInWithCustodian && !username.isEmpty
          self.signInButton?.isHidden = !authUiState.canSignInWithCustodian
          self.signUpButton?.isEnabled = authUiState.canSignInWithCustodian && !username.isEmpty
          self.signUpButton?.isHidden = !authUiState.canSignInWithCustodian
          self.updateClientAuthUi()

          // Generate buttons
          self.generateButton?.isEnabled = !walletExists
          self.generateButton?.isHidden = self.portal == nil
          if let generateButton = self.generateButton {
            generateButton.setTitle(walletExists ? "Wallet already exists" : "Create Wallet", for: .normal)
          }

          // generate Solana button
          self.generateSolanaButton.isEnabled = !solanaWalletExists
          self.generateSolanaButton.isHidden = self.portal == nil
          if let generateSolanaButton = self.generateSolanaButton {
            generateSolanaButton.setTitle(solanaWalletExists ? "Solana Wallet already exists" : "Create Solana Wallet", for: .normal)
          }

          // dApp connection buttons
          self.dappBrowserButton?.isEnabled = walletExists && isWalletOnDevice
          self.dappBrowserButton?.isHidden = !walletExists || !isWalletOnDevice
          self.portalConnectButton?.isEnabled = walletExists && isWalletOnDevice
          self.portalConnectButton?.isHidden = !walletExists || !isWalletOnDevice

          // Backup buttons
          self.gdriveBackupButton?.isEnabled = walletExists && isWalletOnDevice
          self.gdriveBackupButton?.isHidden = !walletExists || !isWalletOnDevice
          self.iCloudBackupButton?.isEnabled = walletExists && isWalletOnDevice
          self.iCloudBackupButton?.isHidden = !walletExists || !isWalletOnDevice
          self.passkeyBackupButton?.isEnabled = walletExists && isWalletOnDevice
          self.passkeyBackupButton?.isHidden = !walletExists || !isWalletOnDevice
          self.passwordBackupButton?.isEnabled = walletExists && isWalletOnDevice
          self.passwordBackupButton?.isHidden = !walletExists || !isWalletOnDevice

          // Firebase Auth & Auth0 Auth buttons (visible once portal is initialized)
          self.firebaseAuthButton?.isHidden = self.portal == nil
          self.auth0AuthButton?.isHidden = self.portal == nil

          // Recover buttons
          self.gdriveRecoverButton?.isEnabled = availableRecoveryMethods.contains(.GoogleDrive)
          self.gdriveRecoverButton?.isHidden = !walletExists
          self.iCloudRecoverButton?.isEnabled = availableRecoveryMethods.contains(.iCloud)
          self.iCloudRecoverButton?.isHidden = !walletExists
          self.passkeyRecoverButton?.isEnabled = availableRecoveryMethods.contains(.Passkey)
          self.passkeyRecoverButton?.isHidden = !walletExists
          self.passwordRecoverButton?.isEnabled = availableRecoveryMethods.contains(.Password)
          self.passwordRecoverButton?.isHidden = !walletExists

          // Signing buttons
          self.signButton?.isEnabled = walletExists && isWalletOnDevice
          self.signButton?.isHidden = !walletExists || !isWalletOnDevice
          self.personalSignButton?.isEnabled = walletExists && isWalletOnDevice
          self.personalSignButton?.isHidden = !walletExists || !isWalletOnDevice
          self.rawSignButton?.isEnabled = walletExists && isWalletOnDevice
          self.rawSignButton?.isHidden = !walletExists || !isWalletOnDevice
          self.signUserOperationButton?.isEnabled = walletExists && isWalletOnDevice
          self.signUserOperationButton?.isHidden = !walletExists || !isWalletOnDevice
          self.sendButton?.isEnabled = walletExists && isWalletOnDevice
          self.sendButton?.isHidden = !walletExists || !isWalletOnDevice
          self.sendUniButton?.isEnabled = walletExists && isWalletOnDevice
          self.sendUniButton?.isHidden = !walletExists || !isWalletOnDevice

          // Other management buttons
          self.deleteKeychainButton?.isEnabled = walletExists && isWalletOnDevice
          self.deleteKeychainButton?.isHidden = !walletExists || !isWalletOnDevice
          // Eject is gated on the credential as well as on the recovery methods: only a custodian
          // API key can reach the org share and `prepare-eject`.
          let canEject = canEjectWallet(resolveCredentialSource(clientAuthSession: clientAuthSession, user: self.user))
          self.ejectButton?.isEnabled = canEject && !availableRecoveryMethods.isEmpty
          self.ejectButton?.isHidden = !canEject || availableRecoveryMethods.isEmpty
          self.ejectAllButton?.isEnabled = canEject && !availableRecoveryMethods.isEmpty
          self.ejectAllButton?.isHidden = !canEject || availableRecoveryMethods.isEmpty

          // Test Receive + Send Assets
          self.receiveAssetButton?.isEnabled = walletExists && isWalletOnDevice
          self.receiveAssetButton?.isHidden = !walletExists || !isWalletOnDevice
          self.sendAssetButton?.isEnabled = walletExists && isWalletOnDevice
          self.sendAssetButton?.isHidden = !walletExists || !isWalletOnDevice

          // Test Generate Solana and backup shares
          self.generateSolanaAndBackupShares.isHidden = self.user == nil

          // Portal test functions
          self.testButton?.isEnabled = walletExists && isWalletOnDevice
          self.testButton?.isHidden = !walletExists || !isWalletOnDevice
          self.testNFTsTrxsBalancesSimTrxButton?.isEnabled = walletExists && isWalletOnDevice
          self.testNFTsTrxsBalancesSimTrxButton?.isHidden = !walletExists || !isWalletOnDevice
          self.testTransactionDetailsButton?.isEnabled = walletExists && isWalletOnDevice
          self.testTransactionDetailsButton?.isHidden = !walletExists || !isWalletOnDevice

          // Test Simulate Transactions functions
          self.testSimulateTransactionButton?.isEnabled = walletExists && isWalletOnDevice
          self.testSimulateTransactionButton?.isHidden = !walletExists || !isWalletOnDevice

          // Text components
          self.addressInformation?.isHidden = !walletExists || !isWalletOnDevice
          self.addressInformation?.isEditable = false
          self.ethBalanceInformation?.isHidden = !walletExists || !isWalletOnDevice
          self.sendAddress?.isHidden = !walletExists || !isWalletOnDevice
          self.url?.isHidden = !walletExists || !isWalletOnDevice

          let client = try await self.portal?.client
          // Not written back while a Client Auth session is active. `PortalAuthProvider` snapshots
          // this flag and rebuilds `PortalAuth` when it changes, so a write-back on every refresh
          // would mint a new `PortalAuth` behind the screen's back, discarding the replay memo and
          // any pending TOTP step. The Client Auth path owns its own copy of the flag instead.
          if clientAuthSession == nil {
            Settings.shared.isAccountAbstracted = client?.isAccountAbstracted ?? false
          }
          self.logger.debug("isAccountAbstracted: \(client?.isAccountAbstracted ?? false)")

          self.logger.debug("ViewController.updateUIComponents() - ✅ Ending loading")

          self.stopLoading()
        } catch {
          self.logger.error("ViewController.UpdateUIComponents() - ❌ Failed to update UI Components: \(error)")
        }
      }
    }
  }

  /***********************************************
   * UI actions
   ***********************************************/

  // Custodian actions

  @IBAction func handleSignIn(_: UIButton) {
    Task {
      do {
        guard let username = username?.text else {
          self.logger.error("ViewController.handleSignIn() - Cannot sign in. No username set.")
          return
        }
        // A custodian sign-in supersedes any restored Client Auth session. Without this the session
        // wins the credential branch in `registerPortal()` and the screen runs against the wrong
        // client. In-memory only: the persisted session survives, and only the Client Auth sign-out
        // button clears it.
        self.clearClientAuthSession()
        self.startLoading()
        let user = try await signIn(username)
        self.logger.debug("ViewController.handleSignIn() - ✅ Signed in! clientId: \(user.clientId), username: \(user.username)")
        self.showStatusView(message: "\(self.successStatus) Signed in!")
        self.portal = try await self.registerPortal()
        self.logger.debug("ViewController.handleSignIn() - ✅ Initialized. Updating UI Components.")
        self.updateUIComponents()
        try await self.populateEthBalance()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleSignIn() - ❌ Error signing in: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error signing in \(error)")
      }
    }
  }

  @IBAction func handleSignOut(_: UIButton) {
    self.signOutLocally()
  }

  /// Returns the screen to its signed-out state, whichever credential was just dropped.
  ///
  /// Extracted from `handleSignOut` so the Client Auth sign-out and the session-invalidated
  /// listener reuse it verbatim. It clears the user on both paths, not just the custodian one:
  /// Client Auth adoption synthesizes a `UserResult` too, and leaving that behind would hand a
  /// blank-key user to the next `registerPortal()`.
  func signOutLocally() {
    self.user = nil
    self.addressInformation?.text = "Address: N/A"
    self.ethBalanceInformation?.text = "ETH Balance: N/A"
    self.portal = nil

    DispatchQueue.main.async {
      self.logoutButton?.isEnabled = false
    }

    self.updateUIComponents()
  }

  @IBAction func handleSignup(_: UIButton) {
    Task {
      do {
        self.logger.debug("ViewController.handleSignUp() - Attempting sign up...")
        guard let username = username?.text else {
          self.logger.error("ViewController.handleSignUp() - Cannot sign up. No username set.")
          return
        }
        // See `handleSignIn`: a custodian sign-up supersedes any restored Client Auth session.
        self.clearClientAuthSession()
        self.startLoading()
        let user = try await signUp(username, isAccountAbstracted: Settings.shared.isAccountAbstracted)
        self.logger.debug("ViewController.handleSignUp() - ✅ Signed up! clientId: \(user.clientId), username: \(user.username)")
        self.showStatusView(message: "\(self.successStatus) Signed up!")
        self.portal = try await self.registerPortal()
        self.logger.debug("ViewController.handleSignUp() - ✅ Portal initialized!")
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleSignUp() - ❌ Error signing up: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error signing up \(error)")
      }
    }
  }

  // Portal wallet actions

  @IBAction func handleDeleteKeychain(_: Any) {
    Task {
      guard let portal else {
        self.showStatusView(message: "\(self.failureStatus) Error Deleting Keychain - Portal not initialized.")
        throw PortalExampleAppError.portalNotInitialized()
      }

      await self.deleteKeychain()
      guard let address = try await portal.addresses[.eip155] else {
        DispatchQueue.main.async {
          if let addressInformation = self.addressInformation {
            addressInformation.text = "N/A"
          }
        }
        return
      }
    }
  }

  @IBAction func handleEject(_: UIButton) {
    Task {
      do {
        guard let enteredPassword = await requestPassword(), !enteredPassword.isEmpty else {
          self.logger.error("ViewController.handleEject() - ❌ No password set by user. Eject will not take place.")
          return
        }

        try self.portal?.setPassword(enteredPassword)

        let privateKey = try await eject(.Password)

        self.logger.info("ViewController.handleEject() - ✅ Successfully ejected wallet. Private key: \(privateKey)")
        self.showStatusView(message: "\(self.successStatus) Private key: \(privateKey)")
      } catch {
        self.stopLoading()
        print("⚠️", error)
        self.logger.error("ViewController.handleEject() - Error ejecting wallet: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error ejecting wallet \(error)")
      }
    }
  }

  @IBAction func handleEjectAll(_: UIButton) {
    Task {
      do {
        guard let enteredPassword = await requestPassword(), !enteredPassword.isEmpty else {
          self.logger.error("ViewController.handleEject() - ❌ No password set by user. Eject will not take place.")
          return
        }

        try self.portal?.setPassword(enteredPassword)

        let privateKey = try await ejectAll(.Password)

        self.logger.info("ViewController.handleEject() - ✅ Successfully ejected wallet. Private key: \(privateKey)")
        self.showStatusView(message: "\(self.successStatus) Private key: \(privateKey)")
      } catch {
        self.stopLoading()
        print("⚠️", error)
        self.logger.error("ViewController.handleEject() - Error ejecting wallet: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error ejecting wallet \(error)")
      }
    }
  }

  @IBAction func handleReceiveAsset(_: UIButton) {
    Task {
      do {
        self.startLoading()

        let chainId = "eip155:10143"
        let params = FundParams(amount: "0.01", token: "NATIVE")

        let response = try await portal?.receiveTestnetAsset(chainId: chainId, params: params)

        if let txHash = response?.data?.txHash {
          self.logger.info("ViewController.handleReceiveAsset() - ✅ Successfully created transaction to fund account")
          self.showStatusView(message: "\(self.successStatus) Successfully created transaction to fund account")
          self.logger.info("ViewController.handleReceiveAsset() - ✅ Transaction Hash: \(txHash)")
          try await self.populateEthBalance()
        }

        self.stopLoading()
      } catch {
        self.stopLoading()
        self.logger.error("Error sending transaction: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error sending transaction: \(error)")
      }
    }
  }

  @IBAction func handleSendAsset(_: UIButton) {
    let defaultAddress = "0xdFd8302f44727A6348F702fF7B594f127dE3A902"
    let defaultAmount = "0.001"

    let alert = UIAlertController(
      title: "Send Asset",
      message: "Enter the recipient address and amount:",
      preferredStyle: .alert
    )
    alert.addTextField { textField in
      textField.placeholder = "0x..."
      textField.text = defaultAddress
      textField.clearButtonMode = .whileEditing
    }
    alert.addTextField { textField in
      textField.placeholder = "Amount (e.g. 0.001)"
      textField.text = defaultAmount
      textField.keyboardType = .decimalPad
      textField.clearButtonMode = .whileEditing
    }
    alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
    alert.addAction(UIAlertAction(title: "Use Default", style: .default) { [weak self] _ in
      self?.sendAsset(to: defaultAddress, amount: defaultAmount)
    })
    alert.addAction(UIAlertAction(title: "Send", style: .default) { [weak self] _ in
      let address = alert.textFields?[0].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? defaultAddress
      let amount = alert.textFields?[1].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? defaultAmount
      self?.sendAsset(
        to: address.isEmpty ? defaultAddress : address,
        amount: amount.isEmpty ? defaultAmount : amount
      )
    })
    present(alert, animated: true)
  }

  private func sendAsset(to address: String, amount: String) {
    Task {
      do {
        self.startLoading()

        let chainId = "eip155:10143"
        // One key per transfer. To retry this exact transfer, reuse the same key so Portal refuses
        // to broadcast it twice.
        let params = SendAssetParams(to: address, amount: amount, token: "NATIVE", idempotencyKey: generateIdempotencyKey())

        let response = try await portal?.sendAsset(chainId: chainId, params: params)

        if let txHash = response?.txHash {
          self.logger.info("ViewController.handleSendAsset() - ✅ Successfully sent transaction")
          self.showStatusView(message: "\(self.successStatus) Successfully sent transaction")
          self.logger.info("ViewController.handleSendAsset() - ✅ Transaction Hash: \(txHash)")
          try await self.populateEthBalance()
        }

        self.stopLoading()
      } catch {
        self.stopLoading()
        self.logger.error("Error sending transaction: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error sending transaction: \(error)")
      }
    }
  }

  /// Sends a transaction with an idempotency key, repeats the identical request with the same key,
  /// then sends a different transaction with that key. Portal must broadcast only the first: the
  /// repeat is rejected with `IDEMPOTENT_REQUEST_ALREADY_COMPLETED` (or `IN_PROGRESS` while the
  /// first is still settling), and the different transaction with `IDEMPOTENCY_KEY_REUSED`.
  @IBAction func handleIdempotencyRejection() {
    Task {
      guard let portal = self.portal else {
        self.showStatusView(message: "\(self.failureStatus) Portal not initialized")
        return
      }
      self.startLoading()
      do {
        let chainId = "eip155:10143"
        let to = "0xdFd8302f44727A6348F702fF7B594f127dE3A902"
        let options = RequestOptions(idempotencyKey: generateIdempotencyKey())
        let transaction = try await portal.buildEip155Transaction(chainId: chainId, params: BuildTransactionParam(to: to, token: "NATIVE", amount: "0.0001")).transaction
        let differentTransaction = try await portal.buildEip155Transaction(chainId: chainId, params: BuildTransactionParam(to: to, token: "NATIVE", amount: "0.0002")).transaction

        // "broadcast <hash>", or the error id Portal rejected the send with.
        func send(_ transaction: Any) async throws -> String {
          do {
            let result = try await portal.request(chainId: chainId, method: .eth_sendTransaction, params: [transaction], options: options)
            return "broadcast \(result.result)"
          } catch let error as PortalMpcError {
            return error.id ?? "PortalMpcError without an id"
          }
        }

        let first = try await send(transaction)
        let repeated = try await send(transaction)
        let different = try await send(differentTransaction)

        let passed = first.hasPrefix("broadcast ")
          && [PortalIdempotencyErrorId.requestAlreadyCompleted, PortalIdempotencyErrorId.requestInProgress].contains(repeated)
          && different == PortalIdempotencyErrorId.keyReused
        let summary = "first: \(first), repeat: \(repeated), different transaction: \(different)"
        if passed {
          self.logger.info("ViewController.handleIdempotencyRejection() - ✅ \(summary)")
        } else {
          self.logger.error("ViewController.handleIdempotencyRejection() - ❌ \(summary)")
        }
        self.showStatusView(message: "\(passed ? self.successStatus : self.failureStatus) Idempotency rejection - \(summary)")
      } catch {
        self.logger.error("ViewController.handleIdempotencyRejection() - ❌ \(error)")
        self.showStatusView(message: "\(self.failureStatus) Idempotency rejection - \(error)")
      }
      self.stopLoading()
    }
  }

  @IBAction func handleGenerateSolanaAndBackupShares(_: Any) {
    Task {
      do {
        self.startLoading()
        self.logger.debug("ViewController.handleGenerateSolanaAndBackupShares() - Starting generate Solana wallet then backup...")
        let result = try await self.generateSolanaWalletAndBackup(withMethod: .iCloud)
        self.logger.debug("ViewController.handleGenerateSolanaAndBackupShares(): ✅ Successfully generated Solana wallet and backed up. Solana Address: \(result.solanaAddress)")
        self.showStatusView(message: "\(self.successStatus) Successfully generated Solana wallet and backed up. Solana Address: \(result.solanaAddress)")
        self.updateUIComponents()
        self.stopLoading()
      } catch {
        self.stopLoading()
        self.logger.error("Error generating Solana wallet and backup shares: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error generating Solana wallet and backup shares: \(error)")
      }
    }
  }

  private func generateSolanaWalletAndBackup(withMethod: BackupMethods) async throws -> (solanaAddress: String, cipherText: String) {
    guard let portal else {
      self.logger.error("ViewController.generateSolanaWalletAndBackup() - Portal not initialized. Please call registerPortal().")
      throw PortalExampleAppError.portalNotInitialized()
    }

    guard let config else {
      self.logger.error("ViewController.generateSolanaWalletAndBackup() - Application configuration not set.")
      throw PortalExampleAppError.configurationNotSet()
    }

    guard let user else {
      throw PortalExampleAppError.userNotLoggedIn()
    }

    guard let client = try await portal.client else {
      throw PortalExampleAppError.clientInformationUnavailable("Could not fetch client.")
    }

    // Resolved before generate-and-backup, which backs up internally — see `backup()`.
    let storage = try resolveBackupShareStorage(
      exchangeUserId: user.exchangeUserId,
      isBackupWithPortalEnabled: client.environment?.backupWithPortalEnabled ?? false,
      isBuiltWithBackupWithPortal: Settings.shared.isBuiltWithBackupWithPortal
    )

    let generateSolanaResult = try await portal.generateSolanaWalletAndBackupShares(.iCloud) { _ in
    }

    if case let .custodian(exchangeUserId) = storage {
      guard let url = URL(string: "\(config.custodianServerUrl)/mobile/\(exchangeUserId)/cipher-text") else {
        throw URLError(.badURL)
      }
      let payload = [
        "backupMethod": withMethod.rawValue,
        "cipherText": generateSolanaResult.cipherText
      ]

      let request = PortalAPIRequest.custodian(url: url, method: .post, payload: payload)
      _ = try await requests.execute(request: request, mappingInResponse: String.self)
    }

    try await generateSolanaResult.storageCallback()

    return (generateSolanaResult.solanaAddress, generateSolanaResult.cipherText)
  }

  public func sendSepoliaTransaction() async throws -> String {
    guard let portal else {
      self.logger.error("ViewController.sendSepoliaTransaction() - ❌ Portal not initialized.")
      throw PortalExampleAppError.portalNotInitialized()
    }

    let chainId = "eip155:10143"
    guard let address = await portal.getAddress(chainId) else {
      self.logger.error("ViewController.sendSepoliaTransaction() - ❌ Address not found.")
      throw PortalExampleAppError.addressNotFound()
    }

    guard let user else {
      self.logger.error("ViewController.sendSepoliaTransaction() - ❌ User not logged in.")
      throw PortalExampleAppError.userNotLoggedIn()
    }

    guard let config else {
      self.logger.error("ViewController.sendSepoliaTransaction() - ❌ Application configuration not set.")
      throw PortalExampleAppError.configurationNotSet()
    }

    _ = try await self.getGasPrice(chainId)

    let configURL = config.custodianServerUrl
    guard let url = URL(string: "\(configURL)/mobile/\(user.exchangeUserId)/transfer") else {
      self.logger.error("ViewController.sendSepoliaTransaction() - ❌ Invalid URL.")
      throw PortalExampleAppError.custodianServerUrlNotSet()
    }

    let payload =
      [
        "chainId": "11155111",
        "address": address,
        "amount": "0.001"
      ]

    do {
      let request = PortalAPIRequest.custodian(url: url, method: .post, payload: payload)
      let jsonDictionary = try await requests.execute(request: request, mappingInResponse: [String: String].self)
      guard let txnHash = jsonDictionary["txHash"] else {
        self.logger.error("ViewController.sendSepoliaTransaction() - ❌ Invalid response type for request.")
        throw PortalExampleAppError.invalidResponseTypeForRequest()
      }

      return txnHash
    } catch {
      self.logger.error("ViewController.sendSepoliaTransaction() - ❌ Error: \(error)")
      throw error
    }
  }

  @IBAction func handleETHProviderHelperMethod(_: Any) {
    Task { @MainActor in
      portal?.ethGasPrice(completion: { result in
        if let data = result.data {
          print("ViewController.handleETHProviderHelperMethod(): ✅ Successfully retrieved ethGasPrice result.data: \(String(describing: data))")
        } else {
          print("ViewController.handleETHProviderHelperMethod(): ❌ failed to retrieved ethGasPrice result: \(String(describing: result))")
        }
      })

      let transactionParam = ETHTransactionParam(from: "4cd042bba0da4b3f37ea36e8a2737dce2ed70db7", to: "4cd042bba0da4b3f37ea36e8a2737dce2ed70db7", value: "0.0001")
      portal?.ethEstimateGas(transaction: transactionParam, completion: { result in
        if let data = result.data {
          print("ViewController.handleETHProviderHelperMethod(): ✅ Successfully retrieved ethEstimateGas result.data: \(String(describing: data))")
        } else {
          print("ViewController.handleETHProviderHelperMethod(): ❌ failed to retrieved ethEstimateGas result: \(String(describing: result))")
        }
      })

      portal?.ethGetBalance(completion: { result in
        if let data = result.data {
          print("ViewController.handleETHProviderHelperMethod(): ✅ Successfully retrieved ethGetBalance result.data: \(String(describing: data))")
        } else {
          print("ViewController.handleETHProviderHelperMethod(): ❌ failed to retrieved ethGetBalance result: \(String(describing: result))")
        }
      })

      portal?.ethSignTransaction(transaction: transactionParam, completion: { result in
        if let data = result.data {
          print("ViewController.handleETHProviderHelperMethod(): ✅ Successfully retrieved ethSignTransaction result.data: \(String(describing: data))")
        } else {
          print("ViewController.handleETHProviderHelperMethod(): ❌ failed to retrieved ethSignTransaction result: \(String(describing: result))")
        }
      })

      portal?.ethSendTransaction(transaction: transactionParam, completion: { result in
        if let data = result.data {
          print("ViewController.handleETHProviderHelperMethod(): ✅ Successfully retrieved ethSendTransaction result.data: \(String(describing: data))")
        } else {
          print("ViewController.handleETHProviderHelperMethod(): ❌ failed to retrieved ethSendTransaction result: \(String(describing: result))")
        }
      })

      portal?.ethSign(message: "0xdeadbeef", completion: { result in
        if let data = result.data {
          print("ViewController.handleETHProviderHelperMethod(): ✅ Successfully retrieved ethSign result.data: \(String(describing: data))")
        } else {
          print("ViewController.handleETHProviderHelperMethod(): ❌ failed to retrieved ethSign result: \(String(describing: result))")
        }
      })

      portal?.ethSignTypedDataV3(message: "0xdeadbeef", completion: { result in
        if let data = result.data {
          print("ViewController.handleETHProviderHelperMethod(): ✅ Successfully retrieved ethSignTypedDataV3 result.data: \(String(describing: data))")
        } else {
          print("ViewController.handleETHProviderHelperMethod(): ❌ failed to retrieved ethSignTypedDataV3 result: \(String(describing: result))")
        }
      })

      portal?.ethSignTypedData(message: "0xdeadbeef", completion: { result in
        if let data = result.data {
          print("ViewController.handleETHProviderHelperMethod(): ✅ Successfully retrieved ethSignTypedData result.data: \(String(describing: data))")
        } else {
          print("ViewController.handleETHProviderHelperMethod(): ❌ failed to retrieved ethSignTypedData result: \(String(describing: result))")
        }
      })

      portal?.personalSign(message: "0xdeadbeef", completion: { result in
        if let data = result.data {
          print("ViewController.handleETHProviderHelperMethod(): ✅ Successfully retrieved personalSign result.data: \(String(describing: data))")
        } else {
          print("ViewController.handleETHProviderHelperMethod(): ❌ failed to retrieved personalSign result: \(String(describing: result))")
        }
      })
    }
  }

  @IBAction func handleGenerate(_: UIButton!) {
    Task {
      do {
        self.startLoading()
        let (ethereum, _) = try await generate()
        let debugMessage = "ViewController.handleGenerate() - ✅ Wallet successfully created! Address: \(String(describing: ethereum))"
        self.logger.log(level: .debug, "\(debugMessage, privacy: .public)")
        self.showStatusView(message: "\(self.successStatus) Wallet generated")
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleGenerate() - ❌ Error creating wallet: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error creating wallet \(error)")
      }
    }
  }

  @IBAction func handleGenerateSolana(_: Any) {
    Task {
      do {
        self.startLoading()
        let solanaAddress = try await generateSolana()
        let debugMessage = "ViewController.handleGenerateSolana() - ✅ Solana wallet successfully created! Address: \(solanaAddress)"
        self.logger.log(level: .debug, "\(debugMessage, privacy: .public)")
        self.showStatusView(message: "\(self.successStatus) Solana wallet generated")
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleGenerateSolana() - ❌ Error creating Solana wallet: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error creating Solana wallet \(error)")
      }
    }
  }

  @IBAction func handleGdriveBackup(_: UIButton!) {
    Task {
      do {
        guard let portal = self.portal else {
          throw PortalExampleAppError.portalNotInitialized()
        }
        guard let user else {
          throw PortalExampleAppError.userNotLoggedIn()
        }
        self.startLoading()
        try portal.setGDriveView(self)
        self.logger.debug("ViewController.handleGdriveBackup() - Starting backup...")
        _ = try await self.backup(user.exchangeUserId, withMethod: .GoogleDrive)
        self.logger.debug("ViewController.handleGdriveBackup(): ✅ Successfully sent custodian cipherText.")
        self.showStatusView(message: "\(self.successStatus) Successfully sent custodian cipherText.")
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleGdriveBackup() - ❌ Error running backup: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error running backup \(error)")
      }
    }
  }

  @IBAction func handleGdriveRecover(_: UIButton!) {
    Task {
      do {
        guard let user else {
          throw PortalExampleAppError.userNotLoggedIn()
        }
        self.startLoading()
        self.logger.debug("ViewController.handleGdriveRecover() - Starting recover...")
        let (ethereum, solana) = try await recover(user.exchangeUserId, withBackupMethod: .GoogleDrive)
        let debugMessage = "ViewController.handleGdriveRecover() - ✅ Wallet successfully recovered! ETH address: \(ethereum), Solana address: \(solana ?? "N/A")"
        self.logger.log(level: .debug, "\(debugMessage, privacy: .public)")
        self.showStatusView(message: "\(self.successStatus) Wallet successfully recovered!")
        DispatchQueue.main.async {
          if let addressInformation = self.addressInformation {
            addressInformation.text = ethereum
          }
        }
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleGdriveRecover() - Error running recover: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error running recover \(error)")
      }
    }
  }

  @IBAction func handleiCloudBackup(_: UIButton!) {
    Task {
      do {
        guard let user else {
          throw PortalExampleAppError.userNotLoggedIn()
        }
        self.startLoading()
        self.logger.debug("ViewController.handleiCloudBackup() - Starting backup...")
        _ = try await self.backup(user.exchangeUserId, withMethod: .iCloud)
        self.logger.debug("ViewController.handleiCloudBackup(): ✅ Successfully sent custodian cipherText.")
        self.showStatusView(message: "\(self.successStatus) Successfully sent custodian cipherText.")
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleiCloudBackup() - ❌ Error running backup: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error running backup \(error)")
      }
    }
  }

  @IBAction func handleiCloudRecover(_: UIButton!) {
    Task {
      do {
        guard let user else {
          throw PortalExampleAppError.userNotLoggedIn()
        }
        self.startLoading()
        self.logger.debug("ViewController.handleiCloudRecover() - Starting recover...")
        let (ethereum, solana) = try await recover(user.exchangeUserId, withBackupMethod: .iCloud)
        let debugMessage = "ViewController.handleiCloudRecover() - ✅ Wallet successfully recovered! ETH address: \(ethereum), Solana address: \(solana ?? "N/A")"
        self.logger.log(level: .debug, "\(debugMessage, privacy: .public)")
        self.showStatusView(message: "\(self.successStatus) Wallet successfully recovered!")
        DispatchQueue.main.async {
          if let addressInformation = self.addressInformation {
            addressInformation.text = ethereum
          }
        }
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleiCloudRecover() - Error running recover: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error running recover \(error)")
      }
    }
  }

  @IBAction func handlePasskeyBackup(_: UIButton!) {
    Task {
      do {
        guard let userId = user?.exchangeUserId else {
          self.logger.error("ViewController.handlePasskeyBackup() - No userId found. Please login before using Portal.")
          return
        }
        self.startLoading()
        self.logger.debug("ViewController.handlPasskeyBackup() - Starting backup...")
        _ = try await self.backup(userId, withMethod: .Passkey)
        self.logger.debug("ViewController.handlePasskeyBackup(): ✅ Successfully sent custodian cipherText.")
        self.showStatusView(message: "\(self.successStatus) Successfully sent custodian cipherText.")
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handlePasskeyBackup() - Error running backup: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error running backup \(error)")
      }
    }
  }

  @IBAction func handlePasskeyRecover(_: UIButton!) {
    Task {
      do {
        guard let userId = user?.exchangeUserId else {
          self.logger.error("ViewController.handlePasskeyRecover() - No userId found. Please login before using Portal.")
          return
        }
        self.startLoading()
        self.logger.debug("ViewController.handlPasskeyRecover() - Starting recover...")
        let (ethereum, solana) = try await recover(userId, withBackupMethod: .Passkey)
        let debugMessage = "ViewController.handlePasskeyRecover() - ✅ Wallet successfully recovered! ETH address: \(ethereum), Solana address: \(solana ?? "N/A")"
        self.logger.log(level: .debug, "\(debugMessage, privacy: .public)")
        self.showStatusView(message: "\(self.successStatus) Wallet successfully recovered!")
        DispatchQueue.main.async {
          if let addressInformation = self.addressInformation {
            addressInformation.text = ethereum
          }
        }
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handlePasskeyRecover() - Error running recover: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error running recover \(error)")
      }
    }
  }

  @IBAction func handlePasswordBackup(_: UIButton!) {
    Task {
      do {
        guard let enteredPassword = await requestPassword(), !enteredPassword.isEmpty else {
          self.logger.error("ViewController.handlePasswordBackup() - ❌ No password set by user. Backup will not take place.")
          return
        }
        guard let userId = user?.exchangeUserId else {
          self.logger.error("ViewController.handlePasswordBackup() - No userId found. Please login before using Portal.")
          return
        }
        self.startLoading()
        // Set the Password for backup
        try self.portal?.setPassword(enteredPassword)
        self.logger.debug("ViewController.handlPasswordBackup() - Starting backup...")
        _ = try await self.backup(userId, withMethod: .Password)
        self.logger.debug("ViewController.handlePasswordBackup(): ✅ Successfully sent custodian cipherText.")
        self.showStatusView(message: "\(self.successStatus) Successfully sent custodian cipherText.")
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handlePasswordBackup() - Error running backup: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error running backup \(error)")
      }
    }
  }

  @IBAction func handlePasswordRecover(_: UIButton!) {
    Task {
      do {
        guard let portal = self.portal else {
          throw PortalExampleAppError.portalNotInitialized()
        }
        guard let enteredPassword = await requestPassword(), !enteredPassword.isEmpty else {
          self.logger.error("ViewController.handlePasswordRecover() - ❌ No password set by user. Recovery will not take place.")
          return
        }
        guard let user else {
          throw PortalExampleAppError.userNotLoggedIn()
        }
        self.startLoading()
        // Set the Password for backup
        try portal.setPassword(enteredPassword)
        self.logger.debug("ViewController.handlPasswordRecover() - Starting recover...")
        let (ethereum, solana) = try await recover(user.exchangeUserId, withBackupMethod: .Password)
        let debugMessage = "ViewController.handlePasswordRecover() - ✅ Wallet successfully recovered! ETH address: \(ethereum), Solana address: \(solana ?? "N/A")"
        self.logger.log(level: .debug, "\(debugMessage, privacy: .public)")
        self.showStatusView(message: "\(self.successStatus) Wallet successfully recovered!")
        DispatchQueue.main.async {
          if let addressInformation = self.addressInformation {
            addressInformation.text = ethereum
          }
        }
        self.updateUIComponents()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handlePasswordRecover() - Error running recover: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error running recover \(error)")
      }
    }
  }

  // MARK: - Firebase Auth & Backup

  @IBAction func handleOpenFirebaseAuth(_: UIButton) {
    let firebaseVC = FirebaseAuthViewController()
    firebaseVC.portal = self.portal
    firebaseVC.user = self.user
    // The second backup/recover/eject surface needs the same credential answer this screen has, or
    // it would offer Eject for a session that cannot reach the org share.
    firebaseVC.credentialSource = resolveCredentialSource(
      clientAuthSession: ClientAuthCoordinator.shared.session,
      user: self.user
    )
    firebaseVC.delegate = self
    let nav = UINavigationController(rootViewController: firebaseVC)
    self.present(nav, animated: true)
  }

  // MARK: - Auth0 Auth & Backup

  /// Adds a floating "Auth0 BYO Auth" button pinned to the visible frame of the
  /// (scroll-view-based) root view, since the storyboard layout is full.
  private func setupAuth0EntryButton() {
    let button = UIButton(type: .system)
    button.setTitle("Auth0 BYO Auth", for: .normal)
    button.titleLabel?.font = .boldSystemFont(ofSize: 15)
    button.backgroundColor = UIColor(red: 0.92, green: 0.36, blue: 0.20, alpha: 1.0)
    button.setTitleColor(.white, for: .normal)
    button.layer.cornerRadius = 8
    button.accessibilityIdentifier = "openAuth0AuthButton"
    button.translatesAutoresizingMaskIntoConstraints = false
    button.isHidden = self.portal == nil
    button.addTarget(self, action: #selector(handleOpenAuth0Auth), for: .touchUpInside)

    self.auth0AuthButton = button
    view.addSubview(button)

    // Pin to the visible frame (not the scroll content) so it floats over the list.
    if let scrollView = view as? UIScrollView {
      NSLayoutConstraint.activate([
        button.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
        button.bottomAnchor.constraint(equalTo: scrollView.frameLayoutGuide.bottomAnchor, constant: -28),
      ])
    } else {
      NSLayoutConstraint.activate([
        button.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
        button.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28),
      ])
    }
    NSLayoutConstraint.activate([
      button.heightAnchor.constraint(equalToConstant: 44),
      button.widthAnchor.constraint(equalToConstant: 170),
    ])
  }

  @objc private func handleOpenAuth0Auth() {
    let auth0VC = Auth0AuthViewController()
    auth0VC.portal = self.portal
    auth0VC.user = self.user
    auth0VC.credentialSource = resolveCredentialSource(
      clientAuthSession: ClientAuthCoordinator.shared.session,
      user: self.user
    )
    auth0VC.delegate = self
    let nav = UINavigationController(rootViewController: auth0VC)
    self.present(nav, animated: true)
  }

  // Portal API actions

  @IBAction func testGetNFTsTrxsBalancesSharesAndSimTrx() {
    Task {
      let chainId = "eip155:10143"

      do {
        let erc20Balances = try await self.getBalances()
        print(erc20Balances)
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully fetched balances.")
        self.showStatusView(message: "\(self.successStatus) Successfully fetched balances.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error fetching balances: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error fetching balances \(error)")
        return
      }
      do {
        let assets = try await self.getAssets(for: "eip155:10143")
        print(assets)
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully fetched  assets for chain eip155:10143.")
        self.showStatusView(message: "\(self.successStatus) Successfully fetched assets for chain eip155:10143.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error fetching assets  for chain eip155:10143: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error fetching assets  for chain eip155:10143 \(error)")
        return
      }

      do {
        let assets = try await self.getAssets(for: "solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1")
        print(assets)
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully fetched  assets for chain solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1.")
        self.showStatusView(message: "\(self.successStatus) Successfully fetched assets for chain solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error fetching assets  for chain solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error fetching assets  for chain solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1 \(error)")
        return
      }
      do {
        let nfts = try await self.getNftAssets(chainId)
        print(nfts)
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully fetched NFT Assets.")
        self.showStatusView(message: "\(self.successStatus) Successfully fetched NFT Assets.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error fetching NFT Assets: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error fetching NFT Assets \(error)")
        return
      }
      do {
        let shares = try await self.getShareMetadata()
        print(shares)
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully fetched share metadata.")
        self.showStatusView(message: "\(self.successStatus) Successfully fetched share metadata.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error fetching share metadata: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error fetching share metadata \(error)")
      }
      do {
        let transactions = try await self.getTransactions(chainId)
        print(transactions)
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully fetched transactions.")
        self.showStatusView(message: "\(self.successStatus) Successfully fetched transactions.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error fetching transactions: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error fetching transactions \(error)")
        return
      }
      do {
        let address = await self.portal?.getAddress(chainId)
        let toAddress = (self.sendAddress?.text?.isEmpty ?? true) ? "0xdFd8302f44727A6348F702fF7B594f127dE3A902" : self.sendAddress?.text
        let transaction = [
          "from": address,
          "to": toAddress,
          "value": "0x10"
        ]
        let simulatedTransaction = try await self.simulateTransaction(chainId, transaction: transaction)
        print(simulatedTransaction)
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully simulated transaction.")
        self.showStatusView(message: "\(self.successStatus) Successfully simulated transaction.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error simulating transaction: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error simulating transaction \(error)")
        return
      }

      // evaluate transaction
      let address = await self.portal?.getAddress(chainId)
      var toAddress = "0xdFd8302f44727A6348F702fF7B594f127dE3A902"
      if let sendAddress = self.sendAddress?.text, !sendAddress.isEmpty {
        toAddress = sendAddress
      }

      let evaluateTransactionParams = EvaluateTransactionParam(to: toAddress, value: "0x10", data: nil, maxFeePerGas: nil, maxPriorityFeePerGas: nil, gas: nil, gasPrice: nil)
      for operationType in EvaluateTransactionOperationType.allCases {
        do {
          print("Running evaluate transaction with operation type: \(operationType.rawValue)")
          let result = try await self.evaluateTransaction(
            chainId: chainId,
            transaction: evaluateTransactionParams,
            operationType: operationType
          )
          print(result)
          self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully evaluated transaction with operation type: \(operationType.rawValue).")
          self.showStatusView(message: "\(self.successStatus) Successfully evaluated transaction with operation type: \(operationType.rawValue).")
        } catch {
          self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error evaluating transaction with operation type: \(operationType.rawValue), Error: \(error)")
          self.showStatusView(message: "\(self.failureStatus) Error evaluating transaction with operation type: \(operationType.rawValue), Error: \(error)")
        }
      }

      do {
        try await testSolGetTransaction("solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1")
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully executed sol_getTransaction request.")
        self.showStatusView(message: "\(self.successStatus) Successfully executed sol_getTransaction request.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error executing sol_getTransaction request: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error executing sol_getTransaction request: \(error)")
      }

      do {
        let buildTransactionParam = BuildTransactionParam(
          to: "0xdFd8302f44727A6348F702fF7B594f127dE3A902",
          token: "ETH",
          amount: "0.001"
        )
        let eip155Transaction = try await self.buildEip155Transaction(params: buildTransactionParam)
        print(eip155Transaction)
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully fetched buildEip155Transaction.")
        self.showStatusView(message: "\(self.successStatus) Successfully fetched buildEip155Transaction.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error fetching buildEip155Transaction: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error fetching buildEip155Transaction \(error)")
        return
      }

      do {
        let buildTransactionParam = BuildTransactionParam(
          to: "GPsPXxoQA51aTJJkNHtFDFYui5hN5UxcFPnheJEHa5Du",
          token: "SOL",
          amount: "0.001"
        )
        let solanaTransaction = try await self.buildSolanaTransaction(params: buildTransactionParam)
        print(solanaTransaction)
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully fetched buildSolanaTransaction.")
        self.showStatusView(message: "\(self.successStatus) Successfully fetched buildSolanaTransaction.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error fetching buildSolanaTransaction: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error fetching buildSolanaTransaction \(error)")
        return
      }

      do {
        let walletCapabilities = try await self.getWalletCapabilities()
        print(walletCapabilities)
        self.logger.info("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ✅ Successfully fetched getWalletCapabilities.")
        self.showStatusView(message: "\(self.successStatus) Successfully fetched getWalletCapabilities.")
      } catch {
        self.logger.error("ViewController.testGetNFTsTrxsBalancesSharesAndSimTrx() - ❌ Error fetching getWalletCapabilities: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error fetching getWalletCapabilities \(error)")
        return
      }
    }
  }

  @IBAction func testGetTransactionDetails() {
    let testCases: [(label: String, chain: String, signature: String)] = [
      ("EVM Transaction (Monad Testnet)", "monad-testnet", "0x7a2ddf1031309d847f3e3b3fb13deebea6c4c8e02dbf7da33ef8717224939a29"),
      ("EVM User Operation (Monad Testnet)", "monad-testnet", "0x87981bfa87da6c5faf4b357179596e14a1d104956b9a97aa8c57680e0e304009"),
      ("Solana Transaction (Devnet)", "solana-devnet", "4U9JaGKb86VtRqoKT1QqY4D6q2LkifKnoewa4vFAZofCxjazRpXB3yWTUY98u1b9GQ9ooeRfDUiNpjed13HUrJ4T"),
      ("Bitcoin Transaction (Testnet)", "bip122:000000000933ea01ad0ee984209779ba-p2wpkh", "cb56ab9f10559c412d4a1ec4adaa46d48df1a4c3da50e6b84b70789ecedfadd0"),
      ("Tron Transaction (Nile)", "tron:nile", "74ffe63b22b1f3c3dd1d7337f8feccab34ef4229be3a2a0548fc2e43d12b8d0f"),
      ("Stellar Transaction (Testnet)", "stellar:testnet", "c21b3ba78255b91b5dcfed56868068e91eb9b963f303e64f78269ea67053ef6b")
    ]

    Task {
      for testCase in testCases {
        do {
          let details = try await self.getTransactionDetails(chain: testCase.chain, signature: testCase.signature)
          print("\(testCase.label):", details)
          self.logger.info("ViewController.testGetTransactionDetails() - ✅ \(testCase.label): success.")
          self.showStatusView(message: "\(self.successStatus) \(testCase.label): success.")
        } catch {
          self.logger.error("ViewController.testGetTransactionDetails() - ❌ \(testCase.label): \(error)")
          self.showStatusView(message: "\(self.failureStatus) \(testCase.label): \(error)")
          return
        }
      }
    }
  }

  @IBAction func sendPressed(_: UIButton!) {
    Task {
      do {
        let trxHash = try await self.sendTransaction()
        self.logger.info("ViewController.handlSend() - ✅ Successfully sent transaction Trx Hash: \(trxHash)")
        self.showStatusView(message: "\(self.successStatus), Trx Hash: \(trxHash)")
      } catch {
        self.logger.error("ViewController.handleSend() - ❌ Error sending transaction: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error sending transaction \(error)")
      }
    }
  }

  @IBAction func usernameChanged(_: Any) {
    let hasUsername = self.username?.text?.count ?? 0 > 3

    self.signInButton?.isEnabled = hasUsername
    self.signUpButton?.isEnabled = hasUsername
  }

  @IBAction func testProviderRequests(_: UIButton) {
    Task {
      do {
        try await self.testSignerRequests()
        try await self.testTransactionRequests()
        try await self.testOtherRequests()

        self.logger.info("ViewController.testProviderRequests() - ✅ Successfully tested provider requests")
        self.showStatusView(message: "\(self.successStatus) Successfully tested provider requests")
      } catch {
        self.logger.error("ViewController.testProviderRequests() - ❌ Error testing transactions: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error testing transactions \(error)")
      }
    }
  }

  @IBAction func handleSign() {
    Task {
      do {
        let chainId = "eip155:10143"

        guard let portal else {
          self.logger.error("ViewController.handlSign() - ❌ Portal not initialized")
          throw PortalExampleAppError.portalNotInitialized()
        }
        guard let address = await portal.getAddress(chainId) else {
          self.logger.error("ViewController.handlSign() - ❌ Address not found")
          throw PortalExampleAppError.addressNotFound()
        }

        self.startLoading()
        let params = [address, "0xdeadbeef"]

        self.logger.debug("Params: \(params)")

        let response = try await portal.request(chainId, withMethod: .eth_sign, andParams: params)

        guard let signature = response.result as? String else {
          self.logger.error("ViewController.handlSign() - ❌ Invalid response type for request:")
          print(response.result)
          throw PortalExampleAppError.invalidResponseTypeForRequest()
        }
        self.logger.info("ViewController.handleSign() - ✅ Successfully signed message: \(signature)")
        self.showStatusView(message: "\(self.successStatus) Successfully signed message")
        self.stopLoading()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleSign() - ❌ Error signing message: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error signing message \(error)")
      }
    }
  }

  @IBAction func handlePersonalSign() {
    Task {
      do {
        let chainId = "eip155:10143"

        guard let portal else {
          self.logger.error("ViewController.handlePersonalSign() - ❌ Portal not initialized")
          throw PortalExampleAppError.portalNotInitialized()
        }
        guard let address = await portal.getAddress(chainId) else {
          self.logger.error("ViewController.handlePersonalSign() - ❌ Address not found")
          throw PortalExampleAppError.addressNotFound()
        }

        self.startLoading()
        let params = ["0xdeadbeef", address]

        self.logger.debug("Params: \(params)")

        guard let response = try? await portal.request(chainId, withMethod: .personal_sign, andParams: params) else {
          self.logger.error("ViewController.handlePersonalSign() - ❌ Failed to process request")
          self.stopLoading()
          return
        }

        guard let signature = response.result as? String else {
          self.logger.error("ViewController.handlePersonalSign() - ❌ Invalid response type for request:")
          print(response.result)
          throw PortalExampleAppError.invalidResponseTypeForRequest()
        }
        self.logger.info("ViewController.handlePersonalSign() - ✅ Successfully signed message: \(signature)")
        self.showStatusView(message: "\(self.successStatus) Successfully signed message")
        self.stopLoading()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handlePersonalSign() - ❌ Error signing message: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error signing message \(error)")
      }
    }
  }

  @IBAction func handleRawSign() {
    Task {
      do {
        let chainId = "eip155:10143"

        guard let portal else {
          self.logger.error("ViewController.handleRawSign() - ❌ Portal not initialized")
          throw PortalExampleAppError.portalNotInitialized()
        }

        self.startLoading()

        let response = try await portal.provider.request(
          chainId: chainId,
          method: .rawSign,
          params: [AnyCodable("74657374")],
          connect: nil,
          options: RequestOptions(signatureApprovalMemo: "test")
        )

        guard let signature = response.result as? String else {
          self.logger.error("ViewController.handleRawSign() - ❌ Invalid response type for request:")
          print(response.result)
          throw PortalExampleAppError.invalidResponseTypeForRequest()
        }
        self.logger.info("ViewController.handleRawSign() - ✅ Successfully signed message: \(signature)")
        self.showStatusView(message: "\(self.successStatus) Successfully signed message")
        self.stopLoading()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleRawSign() - ❌ Error signing message: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error signing message \(error)")
      }
    }
  }

  @IBAction func handleSignUserOperation() {
    Task {
      do {
        let chainId = "eip155:10143"

        guard let portal else {
          self.logger.error("ViewController.handleSignUserOperation() - ❌ Portal not initialized")
          throw PortalExampleAppError.portalNotInitialized()
        }
        guard let address = await portal.getAddress(chainId) else {
          self.logger.error("ViewController.handleSignUserOperation() - ❌ Address not found")
          throw PortalExampleAppError.addressNotFound()
        }

        self.startLoading()

        let userOp: [String: String] = [
          "sender": address,
          "nonce": "0x0",
          "callData": "0x",
          "callGasLimit": "0x5208",
          "verificationGasLimit": "0x5208",
          "preVerificationGas": "0x5208",
          "maxFeePerGas": "0x1",
          "maxPriorityFeePerGas": "0x1"
        ]

        let response = try await portal.provider.request(
          chainId: chainId,
          method: .eth_signUserOperation,
          params: [AnyCodable(userOp)],
          connect: nil,
          options: nil
        )

        guard let transactionHash = response.result as? String else {
          self.logger.error("ViewController.handleSignUserOperation() - ❌ Invalid response type for request:")
          print(response.result)
          throw PortalExampleAppError.invalidResponseTypeForRequest()
        }
        self.logger.info("ViewController.handleSignUserOperation() - ✅ Successfully signed UserOperation, Trx Hash: \(transactionHash)")
        self.showStatusView(message: "\(self.successStatus) Signed UserOperation\nTrx Hash: \(transactionHash)")
        self.stopLoading()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleSignUserOperation() - ❌ Error signing UserOperation: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error signing UserOperation \(error)")
      }
    }
  }

  @IBAction func handleSwaps() {
    do {
      guard let infoDictionary: [String: Any] = Bundle.main.infoDictionary,
            let SWAPS_API_KEY: String = infoDictionary["SWAPS_API_KEY"] as? String
      else {
        self.logger.error("ViewController.handleSwaps() - ❌ Error: Do you have `SWAPS_API_KEY=$(SWAPS_API_KEY)` in your Secrets.xcconfig?")
        throw PortalExampleAppError.environmentNotSet()
      }

      self.startLoading()

      guard let portal else {
        self.logger.error("ViewController.handleSwaps() - ❌ Portal not initialized")
        throw PortalExampleAppError.portalNotInitialized()
      }

      let swaps: PortalSwapsProtocol = PortalSwaps(apiKey: SWAPS_API_KEY, portal: portal)
      let customChainId = "eip155:143"

      Task {
        do {
          let resourcesResult = try await swaps.getSources(forChainId: customChainId)
          self.logger.info("ViewController.handleSwaps() - ✅ Got sources successfully: \(resourcesResult)")
        } catch {
          self.logger.error("ViewController.handleSwaps() - ❌ Unable to get sources with error: \(error)")
          self.showStatusView(message: "\(self.failureStatus) Unable to get sources with error: \(error)")
          self.stopLoading()
        }

        let quoteArgs = QuoteArgs(
          buyToken: "USDC",
          sellToken: "ETH",
          sellAmount: "1000000000000000000"
        )

        var quoteResult: Quote
        do {
          quoteResult = try await swaps.getQuote(args: quoteArgs, forChainId: customChainId)
          print("ViewController.handleSwaps() - ✅ Got quote successfully: \(quoteResult)")
        } catch {
          self.logger.error("ViewController.handleSwaps() - ❌ Unable to get quote with error: \(error)")
          self.showStatusView(message: "\(self.failureStatus) Unable to get quote with error: \(error)")
          self.stopLoading()
          return
        }

        do {
          let sendTransactionResponse = try await portal.request(customChainId, withMethod: .eth_sendTransaction, andParams: [quoteResult.transaction])
          guard let transactionHash = sendTransactionResponse.result as? String else {
            throw PortalExampleAppError.invalidResponseTypeForRequest()
          }

          self.logger.info("ViewController.handleSwaps() - ✅ Successfully called get sources + quotes + submitted trx: \(transactionHash)")
          self.showStatusView(message: "\(self.successStatus) Successfully called get sources + quotes + submitted trx: \(transactionHash)")
        } catch {
          self.logger.error("ViewController.handleSwaps() - ❌ Error making swap: \(error)")
          self.showStatusView(message: "\(self.failureStatus) Error making swap: \(error)")
          self.stopLoading()
        }
      }
    } catch {
      self.stopLoading()
      self.logger.error("ViewController.handleSwaps() - ❌ Error swap: \(error)")
      self.showStatusView(message: "\(self.failureStatus) Error swap: \(error)")
    }
  }

  // Method to display status messages on the UI
  func showStatusView(message: String) {
    self.statusLabel?.text = message
  }

  @IBAction func handleBitcoinP2wpkhSendTrx() {
    Task {
      do {
        self.startLoading()

        guard let portal = self.portal else {
          self.logger.error("ViewController.handleBitcoinP2wpkhSendTrx() - ❌ Portal or address not initialized/found")
          self.stopLoading()
          return
        }

        // Derive inputs for bitcoin p2wpkh testnet tx.
        let chainId = "bip122:000000000933ea01ad0ee984209779ba-p2wpkh"
        let destinationAddress = "tb1q7ynrnrywae5ypxk6fqgzqhqy202ehk7hntqc9j"
        let amount: String = "0.00001"
        let token: String = "NATIVE"

        let params = SendAssetParams(
          to: destinationAddress,
          amount: amount,
          token: token
        )

        let response = try await portal.sendAsset(chainId: chainId, params: params)

        self.logger.info("ViewController.handleBitcoinP2wpkhSendTrx() - ✅ Successfully sent transaction")
        self.showStatusView(message: "\(self.successStatus) Successfully sent transaction")
        self.logger.info("ViewController.handleBitcoinP2wpkhSendTrx() - ✅ Transaction Hash: \(response.txHash)")

        self.stopLoading()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleBitcoinP2wpkhSendTrx() - ❌ Generic error: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error send bitcoin: \(error)")
      }
    }
  }

  @IBAction func handleSolanaSendTrx() {
    Task {
      do {
        self.startLoading()

        guard let portal = self.portal else {
          self.logger.error("ViewController.handleSolanaSendTrx() - ❌ Portal or address not initialized/found")
          self.stopLoading()
          return
        }

        // Setup and address retrieval
        let chainId = "solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1" // Devnet

        let params = SendAssetParams(to: "75ZfLXXsSpycDvHTQuHnGQuYgd2ihb6Bu4viiCCQ7P4H", amount: "0.001", token: "NATIVE", signatureApprovalMemo: "test")

        let response = try await portal.sendAsset(chainId: chainId, params: params)

        self.logger.info("ViewController.handleSolanaSendTrx() - ✅ Successfully sent transaction")
        self.showStatusView(message: "\(self.successStatus) Successfully sent transaction")
        self.logger.info("ViewController.handleSolanaSendTrx() - ✅ Transaction Hash: \(response.txHash)")

        self.stopLoading()
      } catch {
        self.stopLoading()
        self.logger.error("ViewController.handleSolanaSendTrx() - ❌ Generic error: \(error)")
        self.showStatusView(message: "\(self.failureStatus) Error send solana: \(error)")
      }
    }
  }

  @available(iOS 17.0, *)
  @IBAction func didPressSettings(_: Any) {
    openSettingsPage()
  }
}

// MARK: - ETH balance refresh

@available(iOS 16.0, *)
extension ViewController {
  private func startRefreshBalanceTimer() {
    self.refreshBalanceTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
      guard let self else { return }
      Task {
        do {
          try await self.populateEthBalance()
        } catch {
          print("Failed to refresh the the ETH balance. \(error)")
        }
      }
    }
    self.refreshBalanceTimer?.fire()
  }

  private func stopRefreshBalanceTimer() {
    self.refreshBalanceTimer?.invalidate()
  }
}

// MARK: - Settings

@available(iOS 17.0, *)
extension ViewController {
  func openSettingsPage() {
    let settingsView = SettingsView(portal: portal)
    let hostingController = UIHostingController(rootView: settingsView)
    self.present(hostingController, animated: true, completion: nil)
  }
}

// MARK: - Yield Actions

@available(iOS 16.0, *)
extension ViewController {
  /// High-level deposit using the explicit `yieldId` mode. The wallet address is auto-resolved.
  @IBAction func handleYieldDeposit() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task { @MainActor in
      self.logger.info("Starting high-level Yield deposit...")
      do {
        let params = YieldDepositParams(
          target: .yieldId("ethereum-sepolia-link-aave-v3-lending"),
          amount: "0.0000001"
        )
        let options = YieldSubmitOptions(onProgress: { event in
          let hashSuffix = event.hash.map { " \(String($0.prefix(10)))..." } ?? ""
          let message = "Deposit: \(event.step.rawValue) (\(event.index + 1)/\(event.total))\(hashSuffix)"
          Task { @MainActor in
            self.showStatusView(message: message)
          }
        })
        let result = try await portal.yield.yieldxyz.deposit(params: params, options: options)
        self.logger.info("Deposit complete: \(result.hashes) status: \(result.status.rawValue)")
        self.showStatusView(message: "\(self.successStatus) Deposit complete. \(result.hashes.count) tx(s). Yield: \(result.yieldId)")
      } catch {
        self.logger.error("Yield deposit FAILED: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) Deposit FAILED: \(error.localizedDescription)")
      }
    }
  }

  /// High-level withdraw using the `chain` + `token` mode (resolves the yieldId from Portal defaults).
  @IBAction func handleYieldWithdraw() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task { @MainActor in
      self.logger.info("Starting high-level Yield withdraw...")
      do {
        let params = YieldWithdrawParams(
          target: .chainAndToken(chain: "eip155:11155111", token: "ETH"),
          amount: "0.0000001"
        )
        let options = YieldSubmitOptions(onProgress: { event in
          let hashSuffix = event.hash.map { " \(String($0.prefix(10)))..." } ?? ""
          let message = "Withdraw: \(event.step.rawValue) (\(event.index + 1)/\(event.total))\(hashSuffix)"
          Task { @MainActor in
            self.showStatusView(message: message)
          }
        })
        let result = try await portal.yield.yieldxyz.withdraw(params: params, options: options)
        self.logger.info("Withdraw complete: \(result.hashes) status: \(result.status.rawValue)")
        self.showStatusView(message: "\(self.successStatus) Withdraw complete. \(result.hashes.count) tx(s). Yield: \(result.yieldId)")
      } catch {
        self.logger.error("Yield withdraw FAILED: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) Withdraw FAILED: \(error.localizedDescription)")
      }
    }
  }

  /// Fetches validators for a native-staking yield.
  @IBAction func handleYieldGetValidators() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task { @MainActor in
      let yieldId = "monad-testnet-mon-native-staking"
      self.logger.info("Fetching validators for \(yieldId)...")
      do {
        let validators = try await portal.yield.getValidators(yieldId: yieldId)
        self.logger.info("Found \(validators.count) validators for \(yieldId)")
        self.logger.info("The validators: \(validators)")
        self.showStatusView(message: "\(self.successStatus) \(validators.count) validators for \(yieldId)")
      } catch {
        self.logger.error("getValidators FAILED: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) getValidators FAILED: \(error.localizedDescription)")
      }
    }
  }

  @IBAction func handleDiscoverYields() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task {
      self.logger.info("Starting yield discovery...")
      do {
        let request = YieldXyzGetYieldsRequest(
          offset: 0,
          yieldId: "polygon-dai-aave-v3-lending",
          network: "eip155:10143",
          limit: 10,
          type: .lending,
          hasCooldownPeriod: false,
          hasWarmupPeriod: false,
          token: "0x8f3Cf7ad23Cd3CaDbD9735AFf958023239c6A063",
          inputToken: "0x8f3Cf7ad23Cd3CaDbD9735AFf958023239c6A063",
          provider: "aave",
          search: "DAI",
          sort: .statusEnterDesc
        )

        let response = try await portal.yield.yieldxyz.discover(request: request)

        // Handle success response
        if let rawResponse = response.data?.rawResponse {
          let success = !rawResponse.items.isEmpty || rawResponse.total == 0

          self.logger.info("Yield discovery \(success ? "SUCCESS" : "FAILED")")

          self.showStatusView(message: "\(success ? self.successStatus : self.failureStatus) Yield discovery")

          // Log comprehensive results for debugging
          self.logDiscoverYieldsResults(request: request, response: rawResponse)
        } else {
          self.logger.error("Yield discovery FAILED: \(response.error ?? "")")
        }
      } catch {
        self.logger.error("Yield discovery FAILED: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) Yield discovery FAILED: \(error.localizedDescription)")
      }
    }
  }

  @IBAction func handleEnterYield() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task {
      self.logger.info("Starting yield entry flow for Sepolia USDC Aave v3 lending")

      do {
        let chainId = "eip155:10143" // Monad Testnet
        guard let userAddress = await portal.getAddress(chainId) else {
          self.logger.error("No Ethereum address found")
          self.showStatusView(message: "\(self.failureStatus) No Ethereum address found")
          return
        }

        self.logger.info("User address: \(userAddress)")

        // First, discover the specific yield to ensure it's available
        let discoverRequest = YieldXyzGetYieldsRequest(
          yieldId: "ethereum-sepolia-link-aave-v3-lending",
          network: "eip155:10143",
          limit: 1
        )

        self.logger.info("Discovering yield: \(discoverRequest.yieldId ?? "nil")")
        let discoverResponse = try await portal.yield.yieldxyz.discover(request: discoverRequest)

        if let rawResponse = discoverResponse.data?.rawResponse {
          // Log discovery results
          self.logDiscoverYieldsResults(request: discoverRequest, response: rawResponse)

          if !rawResponse.items.isEmpty {
            let yield = rawResponse.items.first!

            // Check if yield is available for entry
            if yield.status.enter {
              // Use a very small amount for testing
              let amount = "0.000001"
              self.logger.info("Entering yield with amount: \(amount) LINK")

              let enterRequest = YieldXyzEnterRequest(
                yieldId: yield.id,
                address: userAddress,
                arguments: YieldXyzEnterArguments(
                  amount: amount,
                  executionMode: .batched
                )
              )

              let enterResponse = try await portal.yield.yieldxyz.enter(request: enterRequest)
              if let enterRawResponse = enterResponse.data?.rawResponse {
                // Log yield entry results
                self.logYieldEntryResults(response: enterRawResponse)

                // Process transactions sequentially
                let sortedTransactions = (enterRawResponse.transactions).sorted { $0.stepIndex < $1.stepIndex }
                self.logger.info("Processing \(sortedTransactions.count) transactions sequentially")

                for (index, transaction) in sortedTransactions.enumerated() {
                  self.logTransactionDetails(transaction: transaction, index: index, total: sortedTransactions.count)

                  // Sign and submit the transaction
                  if transaction.unsignedTransaction != nil && transaction.status == .CREATED {
                    self.logger.info("Starting sequential processing of transaction \(transaction.id)")
                    let success = await signAndSubmitTransactionSequential(transaction: transaction, portal: portal)
                    if !success {
                      self.logger.error("Failed to process transaction \(transaction.id), stopping sequence")
                      break
                    } else {
                      self.logger.info("Successfully completed transaction \(transaction.id), proceeding to next transaction")
                    }
                  } else {
                    self.logger.info("Skipping transaction \(transaction.id) - no unsigned transaction or not in CREATED status")
                  }
                }

                self.showStatusView(message: "\(self.successStatus) Yield entry initiated successfully")
              } else {
                self.logger.error("Enter yield failed with error: \(discoverResponse.error ?? "")")
                self.showStatusView(message: "\(self.failureStatus) Yield is not available for entry")
              }
            } else {
              self.logger.error("Yield is not available for entry (status.enter = false)")
              self.showStatusView(message: "\(self.failureStatus) Yield is not available for entry")
            }
          } else {
            self.logger.error("Yield not found in discovery results")
            self.showStatusView(message: "\(self.failureStatus) Yield not found in discovery results")
          }
        } else {
          self.logger.error("Yield not found in discovery results with error: \(discoverResponse.error ?? "")")
          self.showStatusView(message: "\(self.failureStatus) Yield not found in discovery results")
        }

      } catch {
        self.logger.error("Exception during yield entry: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) Yield entry FAILED: \(error.localizedDescription)")
      }
    }
  }

  @IBAction func handleGetYieldPosition() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task {
      do {
        self.startLoading()

        // Get user's Ethereum address
        let chainId = "eip155:10143" // Monad Testnet
        let userAddress = await portal.getAddress(chainId)

        guard let address = userAddress else {
          self.logger.error("No Ethereum address found")
          self.showStatusView(message: "\(self.failureStatus) No Ethereum address found")
          self.stopLoading()
          return
        }

        self.logger.info("Getting yield balances for address: \(address)")

        // Create balance request for Sepolia testnet
        let balanceRequest = YieldXyzGetBalancesRequest(
          queries: [
            YieldXyzBalanceQuery(
              address: address,
              network: chainId // Monad Testnet
            )
          ]
        )

        // Fetch yield balances
        let response = try await portal.yield.yieldxyz.getBalances(request: balanceRequest)

        if let rawResponse = response.data?.rawResponse {
          self.logger.info("Successfully retrieved yield balances")
          self.logger.info("Found \(rawResponse.items.count) yield positions")
          self.logger.info("Errors: \(rawResponse.errors)")

          if rawResponse.items.isEmpty {
            self.logger.info("No yield positions found for this address")
            self.showStatusView(message: "\(self.successStatus) No yield positions found")
          } else {
            // Log balance details
            self.logYieldBalanceDetails(items: rawResponse.items)

            // Fetch historical actions
            do {
              let actionsRequest = YieldXyzGetHistoricalActionsRequest(address: address)
              let actionsResult = try await portal.yield.yieldxyz.getHistoricalActions(request: actionsRequest)
              if let actions = actionsResult.data?.rawResponse {
                let totalActions = actions.total ?? actions.items.count
                self.logger.info("Total actions: \(totalActions)")

                // Log first 2 actions
                self.logYieldActionDetails(actions: actions.items)

                // Fetch single transaction detail for first transaction if available
                if let firstTransaction = actions.items.first?.transactions.first {
                  self.logger.info("Fetching details for first transaction: \(firstTransaction.id)")

                  do {
                    let txResponse = try await portal.yield.yieldxyz.getTransaction(transactionId: firstTransaction.id)
                    if let t = txResponse.data?.rawResponse {
                      let hashStr = t.hash ?? "nil"
                      self.logger.info("Fetched txn \(t.id) status=\(t.status.rawValue) hash=\(hashStr)")
                    } else {
                      self.logger.warning("Failed fetching txn \(firstTransaction.id) with error: \(txResponse.error ?? "")")
                    }
                  } catch {
                    self.logger.warning("Failed fetching txn \(firstTransaction.id): \(error.localizedDescription)")
                  }
                } else {
                  self.logger.info("No transactions found to fetch details for")
                }
              } else {
                self.logger.info("Yield get historical actions failed with error: \(actionsResult.error ?? "")")
              }
            } catch {
              self.logger.warning("Failed to fetch actions: \(error.localizedDescription)")
            }

            self.showStatusView(message: "\(self.successStatus) Found \(rawResponse.items.count) yield positions")
          }
        } else {
          self.logger.error("Response structure is missing rawResponse data")
          self.showStatusView(message: "\(self.failureStatus) Response structure error")
        }

        self.stopLoading()
      } catch {
        self.logger.error("Exception during yield balance retrieval: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) Yield balance retrieval FAILED: \(error.localizedDescription)")
        self.stopLoading()
      }
    }
  }

  @IBAction func handleManageYield() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task {
      do {
        self.startLoading()

        // Get user's Ethereum address
        let chainId = "eip155:10143" // Monad Testnet
        let userAddress = await portal.getAddress(chainId)

        guard let address = userAddress else {
          self.logger.error("No Ethereum address found")
          self.showStatusView(message: "\(self.failureStatus) No Ethereum address found")
          self.stopLoading()
          return
        }

        self.logger.info("Starting yield management flow")
        self.logger.info("User address: \(address)")

        // Step 1: Get yield balances to check existing positions
        self.logger.info("Getting yield balances...")
        let balanceRequest = YieldXyzGetBalancesRequest(
          queries: [
            YieldXyzBalanceQuery(
              address: address,
              network: chainId // Monad Testnet
            )
          ]
        )

        let balanceResponse = try await portal.yield.yieldxyz.getBalances(request: balanceRequest)

        guard let balanceRawResponse = balanceResponse.data?.rawResponse else {
          self.logger.error("Response structure is missing rawResponse data for balances")
          self.showStatusView(message: "\(self.failureStatus) Failed to get yield balances")
          self.stopLoading()
          return
        }

        if balanceRawResponse.items.isEmpty {
          self.logger.info("No yield positions found for this address")
          self.showStatusView(message: "\(self.successStatus) No yield positions found")
          self.stopLoading()
          return
        }

        self.logger.info("Found \(balanceRawResponse.items.count) yield positions")

        // Step 2: Find yield position with pending actions
        var selectedYieldId: String?
        var selectedPassthrough: String?
        var selectedAction: YieldXyzActionType?

        for item in balanceRawResponse.items {
          self.logger.info("Checking yield ID: \(item.yieldId)")
          for balance in item.balances {
            self.logger.info("Balance: \(balance.amount) \(balance.token.symbol)")
            self.logger.info("Pending Actions: \(balance.pendingActions)")

            if !balance.pendingActions.isEmpty {
              selectedYieldId = item.yieldId
              if let pendingAction = balance.pendingActions.first {
                selectedPassthrough = pendingAction.passthrough
                selectedAction = pendingAction.type
                self.logger.info("Found yield with pending actions: \(item.yieldId)")
                self.logger.info("Using passthrough: \(selectedPassthrough ?? "nil")")
                self.logger.info("Using action: \(selectedAction?.rawValue ?? "nil")")
              }
              break
            }
          }
          if selectedYieldId != nil { break }
        }

        guard let finalYieldId = selectedYieldId,
              let finalPassthrough = selectedPassthrough,
              let finalAction = selectedAction
        else {
          self.logger.info("No yield positions with pending actions found")
          self.showStatusView(message: "\(self.successStatus) No yield positions with pending actions found")
          self.stopLoading()
          return
        }

        // Step 3: Call manageYield with the selected yield, action, and passthrough
        self.logger.info("Calling manageYield for yield: \(finalYieldId)")
        self.logger.info("Using passthrough: \(finalPassthrough)")
        self.logger.info("Using action: \(finalAction.rawValue)")

        let manageRequest = YieldXyzManageYieldRequest(
          yieldId: finalYieldId,
          address: address,
          action: finalAction,
          passthrough: finalPassthrough
        )

        let manageResponse = try await portal.yield.yieldxyz.manage(request: manageRequest)

        if let manageRawResponse = manageResponse.data?.rawResponse {
          self.showStatusView(message: "\(self.successStatus) Successfully initiated yield management")

          self.logYieldManagementResponse(manageRawResponse)

          // Process transactions sequentially, waiting for each to be mined
          let sortedTransactions = manageRawResponse.transactions.sorted { $0.stepIndex < $1.stepIndex }

          for (index, transaction) in sortedTransactions.enumerated() {
            self.logTransactionDetails(transaction: transaction, index: index, total: sortedTransactions.count)

            // Sign and submit the transaction
            if transaction.unsignedTransaction != nil && transaction.status == .CREATED {
              let success = await signAndSubmitTransactionSequential(transaction: transaction, portal: portal)
              if !success {
                self.logger.error("Failed to process transaction \(transaction.id), stopping sequence")
                break
              }
            }
          }
        } else {
          self.logger.error("Failed exception during yield management: \(manageResponse.error ?? "")")
          self.showStatusView(message: "\(self.failureStatus) Yield management FAILED: \(manageResponse.error ?? "")")
        }

        self.stopLoading()
      } catch {
        self.logger.error("Failed exception during yield management: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) Yield management FAILED: \(error.localizedDescription)")
        self.stopLoading()
      }
    }
  }

  @IBAction func handleExitYield() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task {
      do {
        self.startLoading()

        // Get user's Ethereum address
        let chainId = "eip155:10143" // Monad Testnet
        let userAddress = await portal.getAddress(chainId)

        guard let address = userAddress else {
          self.logger.error("No Ethereum address found")
          self.showStatusView(message: "\(self.failureStatus) No Ethereum address found")
          self.stopLoading()
          return
        }

        self.logger.info("Starting yield exit flow for Ethereum ETH Lido staking")
        self.logger.info("User address: \(address)")

        // Use a very small amount for testing
        let amount = "0.001"
        self.logger.info("Exiting yield with amount: \(amount) ETH")

        let exitRequest = YieldXyzExitRequest(
          yieldId: "ethereum-sepolia-link-aave-v3-lending",
          address: address,
          arguments: YieldXyzEnterArguments(amount: amount)
        )

        let exitResponse = try await portal.yield.yieldxyz.exit(request: exitRequest)

        if let exitRawResponse = exitResponse.data?.rawResponse {
          self.showStatusView(message: "\(self.successStatus) Successfully initiated yield exit")

          self.logYieldExitResponse(exitRawResponse)

          // Process transactions sequentially, waiting for each to be mined
          let sortedTransactions = exitRawResponse.transactions.sorted { $0.stepIndex < $1.stepIndex }
          self.logger.info("Processing \(sortedTransactions.count) transactions sequentially")

          for (index, transaction) in sortedTransactions.enumerated() {
            self.logDetailedTransactionProcessing(transaction: transaction, index: index, total: sortedTransactions.count)

            // Sign and submit the transaction
            if transaction.unsignedTransaction != nil && transaction.status == .CREATED {
              self.logger.info("Starting sequential processing of transaction \(transaction.id)")
              let success = await signAndSubmitTransactionSequential(transaction: transaction, portal: portal)
              if !success {
                self.logger.error("Failed to process transaction \(transaction.id), stopping sequence")
                break
              }
              self.logger.info("Successfully completed transaction \(transaction.id), proceeding to next transaction")
            } else {
              self.logger.info("Skipping transaction \(transaction.id) - no unsigned transaction or not in CREATED status")
            }
          }
        } else {
          self.logger.error("Failed exception during yield exit: \(exitResponse.error ?? "")")
          self.showStatusView(message: "\(self.failureStatus) Yield exit FAILED: \(exitResponse.error ?? "")")
        }

        self.stopLoading()
      } catch {
        self.logger.error("Failed exception during yield exit: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) Yield exit FAILED: \(error.localizedDescription)")
        self.stopLoading()
      }
    }
  }
}

// MARK: - Yield Helper Functions

/// Includes logging helpers, transaction processing, and yield operation utilities
@available(iOS 16.0, *)
extension ViewController {
  private func logDiscoverYieldsResults(request: YieldXyzGetYieldsRequest, response: YieldXyzGetYieldsRawResponse) {
    self.logger.info("Found \(response.items.count) yield opportunities (total: \(response.total))")
    self.logger.info("Request parameters: offset=\(request.offset ?? 0), limit=\(request.limit ?? 10)")
    self.logger.info("Network: \(request.network ?? "nil")")
    self.logger.info("Type: \(request.type?.rawValue ?? "nil")")
    self.logger.info("Provider: \(request.provider ?? "nil")")
    self.logger.info("Search term: \(request.search ?? "nil")")
    self.logger.info("Yield ID: \(request.yieldId ?? "nil")")
    self.logger.info("Token: \(request.token ?? "nil")")
    self.logger.info("Input Token: \(request.inputToken ?? "nil")")

    // Log first 5 yield opportunities
    for (index, opportunity) in response.items.prefix(5).enumerated() {
      let apyPercentage = String(format: "%.2f", opportunity.rewardRate.total * 100)
      self.logger.info("Yield \(index + 1): \(opportunity.metadata.name) - APY: \(apyPercentage)% - Network: \(opportunity.network)")
    }
  }

  private func logYieldEntryResults(response: YieldXyzEnterRawResponse) {
    self.logger.info("Successfully initiated yield entry")
    self.logger.info("Action ID: \(response.id)")
    self.logger.info("Status: \(response.status.rawValue)")
    self.logger.info("Intent: \(response.intent.rawValue)")
    self.logger.info("Type: \(response.type.rawValue)")
    self.logger.info("Yield ID: \(response.yieldId)")
    self.logger.info("Amount: \(response.amount ?? "")")
    self.logger.info("Amount Raw: \(response.amountRaw ?? "")")
    self.logger.info("Amount USD: \(response.amountUsd ?? "")")
    self.logger.info("Execution Pattern: \(response.executionPattern.rawValue)")
    self.logger.info("Transactions: \(response.transactions.count)")
  }

  private func logTransactionDetails(transaction: YieldXyzActionTransaction, index: Int, total: Int) {
    self.logger.info("=== Processing Transaction \(index + 1)/\(total) ===")
    self.logger.info("Transaction: \(transaction.title) - Status: \(transaction.status.rawValue)")
    self.logger.info("Transaction ID: \(transaction.id)")
    self.logger.info("Network: \(transaction.network)")
    self.logger.info("Type: \(transaction.type.rawValue)")
    self.logger.info("Step Index: \(transaction.stepIndex)")
    self.logger.info("Gas Estimate: \(transaction.gasEstimate ?? "N/A")")
  }

  /// Logs detailed information about yield balance items
  /// - Parameter items: Array of yield balance items to log
  private func logYieldBalanceDetails(items: [YieldXyzGetBalancesItem]) {
    for item in items {
      self.logger.info("Yield ID: \(item.yieldId)")
      for balance in item.balances {
        self.logger.info("Balance: \(balance.amount) \(balance.token.symbol)")
        self.logger.info("Amount Raw: \(balance.amountRaw)")
        self.logger.info("Type: \(balance.type)")
        self.logger.info("Is Earning: \(balance.isEarning?.description ?? "nil")")
        self.logger.info("Amount USD: \(balance.amountUsd ?? "nil")")
        self.logger.info("Token: \(balance.token.name) (\(balance.token.address))")
        self.logger.info("Network: \(balance.token.network)")
      }
    }
  }

  /// Logs detailed information about yield action items (first 2 actions)
  /// - Parameter actions: Array of yield action items to log
  private func logYieldActionDetails(actions: [YieldXyzEnterRawResponse]) {
    for action in actions.prefix(2) {
      self.logger.info("Action \(action.id) intent=\(action.intent.rawValue) status=\(action.status.rawValue)")
      for transaction in action.transactions {
        let hashStr = transaction.hash ?? "nil"
        self.logger.info("  Txn \(transaction.id) \(transaction.title) status=\(transaction.status.rawValue) hash=\(hashStr)")
      }
    }
  }

  /// Logs detailed information about yield management response
  /// - Parameter response: The yield management raw response to log
  private func logYieldManagementResponse(_ response: YieldXyzManageYieldRawResponse) {
    self.logger.info("Successfully initiated yield management")
    self.logger.info("Action ID: \(response.id)")
    self.logger.info("Status: \(response.status.rawValue)")
    self.logger.info("Intent: \(response.intent.rawValue)")
    self.logger.info("Type: \(response.type.rawValue)")
    self.logger.info("Yield ID: \(response.yieldId)")
    self.logger.info("Amount: \(response.amount ?? "nil")")
    self.logger.info("Amount Raw: \(response.amountRaw ?? "nil")")
    self.logger.info("Amount USD: \(response.amountUsd ?? "nil")")
    self.logger.info("Execution Pattern: \(response.executionPattern.rawValue)")
    self.logger.info("Transactions: \(response.transactions.count)")
  }

  /// Logs detailed information about yield exit response
  /// - Parameter response: The yield exit raw response to log
  private func logYieldExitResponse(_ response: YieldXyzExitRawResponse) {
    self.logger.info("Successfully initiated yield exit")
    self.logger.info("Action ID: \(response.id)")
    self.logger.info("Status: \(response.status.rawValue)")
    self.logger.info("Intent: \(response.intent.rawValue)")
    self.logger.info("Type: \(response.type.rawValue)")
    self.logger.info("Yield ID: \(response.yieldId)")
    self.logger.info("Amount: \(response.amount ?? "nil")")
    self.logger.info("Amount Raw: \(response.amountRaw ?? "nil")")
    self.logger.info("Amount USD: \(response.amountUsd ?? "nil")")
    self.logger.info("Execution Pattern: \(response.executionPattern.rawValue)")
    self.logger.info("Transactions: \(response.transactions.count)")
  }

  /// Logs detailed information about transaction processing
  /// - Parameters:
  ///   - transaction: The transaction being processed
  ///   - index: The current transaction index (0-based)
  ///   - total: The total number of transactions
  private func logDetailedTransactionProcessing(transaction: YieldXyzActionTransaction, index: Int, total: Int) {
    self.logger.info("=== Processing Transaction \(index + 1)/\(total) ===")
    self.logger.info("Transaction: \(transaction.title) - Status: \(transaction.status.rawValue)")
    self.logger.info("Transaction ID: \(transaction.id)")
    self.logger.info("Network: \(transaction.network)")
    self.logger.info("Type: \(transaction.type.rawValue)")
    self.logger.info("Step Index: \(transaction.stepIndex)")
    self.logger.info("Gas Estimate: \(transaction.gasEstimate ?? "N/A")")
  }

  private func signAndSubmitTransactionSequential(
    transaction: YieldXyzActionTransaction,
    portal: PortalProtocol
  ) async -> Bool {
    do {
      self.logger.info("Signing and submitting transaction: \(transaction.id)")

      // Parse the unsigned transaction - it comes as AnyCodable wrapping a JSON string
      let unsignedTxJson: String
      if let unsignedTransaction = transaction.unsignedTransaction {
        unsignedTxJson = unsignedTransaction
      } else {
        self.logger.error("Unsigned transaction is not in the expected format: \(String(describing: transaction.unsignedTransaction))")
        return false
      }

      // Parse the JSON string to get transaction parameters
      guard let jsonData = unsignedTxJson.data(using: .utf8),
            let txParams = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
      else {
        self.logger.error("Failed to parse transaction JSON: \(unsignedTxJson)")
        return false
      }

      self.logger.info("Transaction params: \(txParams)")

      // Create ETHTransactionParam from the parsed JSON
      let ethTransaction = ETHTransactionParam(
        from: txParams["from"] as? String ?? "",
        to: txParams["to"] as? String ?? "",
        value: txParams["value"] as? String ?? "0x0",
        data: txParams["data"] as? String ?? ""
      )

      self.logger.info("ETH Transaction created for signing")

      // Determine the correct chain ID based on the transaction's network
      let chainId = transaction.network

      // Sign and send the transaction
      let sendTransactionResponse = try await portal.request(chainId, withMethod: .eth_sendTransaction, andParams: [ethTransaction])

      if let txHash = sendTransactionResponse.result as? String {
        self.logger.info("Transaction submitted successfully: \(txHash)")

        // Track the transaction with the yield system
        do {
          let trackTransactionResponse = try await portal.yield.yieldxyz.track(transactionId: transaction.id, txHash: txHash)
          self.logger.info("Transaction tracking successful - with id: \(trackTransactionResponse.data?.rawResponse.id ?? "unknown")")
        } catch {
          self.logger.warning("Failed to track transaction (continuing anyway): \(error.localizedDescription)")
        }

        // Wait for transaction to be mined and confirmed
        self.logger.info("Waiting for transaction \(txHash) to be confirmed on-chain before proceeding...")
        let mined = await waitForTransactionConfirmation(txHash: txHash, chainId: chainId, portal: portal)
        if mined {
          self.logger.info("✅ Transaction \(txHash) confirmed on-chain - proceeding to next transaction")
          return true
        } else {
          self.logger.error("❌ Transaction \(txHash) failed to be confirmed - stopping sequence")
          return false
        }
      } else {
        self.logger.error("Failed to submit transaction: No result returned")
        return false
      }

    } catch {
      self.logger.error("Exception during transaction signing/submission: \(error.localizedDescription)")
      return false
    }
  }

  func waitForTransactionConfirmation(
    txHash: String,
    chainId: String,
    portal: PortalProtocol,
    maxAttempts: Int = 30,
    waitingInSeconds: Int = 2
  ) async -> Bool {
    self.logger.info("Waiting for transaction confirmation: \(txHash) on chain: \(chainId)")

    for attempt in 0 ..< maxAttempts {
      do {
        // Wait `waitingInSeconds` seconds between attempts
        let waitingTimeInNanoSeconds: UInt64 = .init(waitingInSeconds * 1_000_000_000)
        try await Task.sleep(nanoseconds: waitingTimeInNanoSeconds)

        // Check transaction receipt
        let response = try await portal.request(chainId, withMethod: .eth_getTransactionReceipt, andParams: [txHash])
        // The result is wrapped in a PortalProviderRpcResponse
        if let innerResponse = response.result as? EthTransactionResponse {
          // The actual receipt is in innerResponse.result
          if let status = innerResponse.result?.status {
            if status == "0x1" {
              self.logger.info("Transaction \(txHash) confirmed successfully after \(attempt + 1) attempts")
              return true
            } else {
              self.logger.error("Transaction \(txHash) failed (reverted) after \(attempt + 1) attempts")
              return false
            }
          } else {
            self.logger.info("Transaction \(txHash) receipt found but status not available, attempt \(attempt + 1)/\(maxAttempts)")
          }
        } else {
          self.logger.info("Transaction \(txHash) not yet mined, attempt \(attempt + 1)/\(maxAttempts)")
        }
      } catch {
        self.logger.error("Error checking transaction confirmation: \(error.localizedDescription)")
      }
    }

    self.logger.error("Transaction \(txHash) not confirmed after \(maxAttempts) attempts")
    return false
  }
}

// MARK: - Lifi Trading Actions

@available(iOS 16.0, *)
extension ViewController {
  @IBAction func handleGetAQuote() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task {
      self.logger.info("Starting Lifi quote request...")
      do {
        // Get the user's address from the Monad Mainnet
        let chainId = "eip155:143"
        guard let address = await portal.getAddress(chainId) else {
          self.logger.error("Lifi quote FAILED: Could not get address for chain \(chainId)")
          self.showStatusView(message: "\(self.failureStatus) Lifi quote: Address not found")
          return
        }

        let request = LifiQuoteRequest(
          fromChain: TradingConfig.fromChainId,
          toChain: TradingConfig.toChainId,
          fromToken: TradingConfig.fromToken,
          toToken: TradingConfig.toToken,
          fromAddress: address,
          fromAmount: TradingConfig.fromAmount
        )

        let response = try await portal.trading.lifi.getQuote(request: request)

        // Handle success response
        if let rawResponse = response.data?.rawResponse {
          self.logger.info("Lifi quote SUCCESS")
          self.showStatusView(message: "\(self.successStatus) Lifi quote")

          // Log comprehensive results for debugging
          self.logLifiQuoteResults(request: request, response: rawResponse)

          // Sign and submit the transaction if transactionRequest is available
          if let transactionRequest = rawResponse.transactionRequest {
            self.logger.info("Processing Lifi transaction request...")
            let result = await self.signAndSubmitLifiTransaction(
              transactionRequest: transactionRequest,
              fromChainId: request.fromChain,
              portal: portal
            )
            if result.success {
              self.logger.info("Lifi transaction submitted successfully")
              self.showStatusView(message: "\(self.successStatus) Lifi transaction submitted")
            } else {
              self.logger.error("Lifi transaction failed")
              self.showStatusView(message: "\(self.failureStatus) Lifi transaction failed")
            }
          } else {
            self.logger.info("No transaction request available in quote response")
          }

        } else {
          self.logger.error("Lifi quote FAILED: \(response.error ?? "Unknown error")")
          self.showStatusView(message: "\(self.failureStatus) Lifi quote: \(response.error ?? "Unknown error")")
        }
      } catch {
        self.logger.error("Lifi quote FAILED: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) Lifi quote: \(error.localizedDescription)")
      }
    }
  }

  @IBAction func handleGetRoutes() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task {
      self.logger.info("=== LiFi Routes Integration Example ===")
      do {
        // Get the user's address from Base chain (where we'll start)
        let fromChainId = TradingConfig.fromChainId
        guard let address = await portal.getAddress(fromChainId) else {
          self.logger.error("Lifi routes FAILED: Could not get address for chain \(fromChainId)")
          self.showStatusView(message: "\(self.failureStatus) Lifi routes: Address not found")
          return
        }

        let request = LifiRoutesRequest(
          fromChainId: fromChainId,
          fromAmount: TradingConfig.fromAmount,
          fromTokenAddress: TradingConfig.fromToken,
          toChainId: TradingConfig.toChainId,
          toTokenAddress: TradingConfig.toToken,
          fromAddress: address
        )

        self.logLifiRoutesRequest(request: request, walletAddress: address)

        let response = try await portal.trading.lifi.getRoutes(request: request)

        // Handle success response
        guard let rawResponse = response.data?.rawResponse else {
          self.logger.error("Lifi routes FAILED: \(response.error ?? "Unknown error")")
          self.showStatusView(message: "\(self.failureStatus) Lifi routes: \(response.error ?? "Unknown error")")
          return
        }

        let routes = rawResponse.routes
        guard !routes.isEmpty else {
          self.logger.error("Lifi routes FAILED: No routes returned")
          self.showStatusView(message: "\(self.failureStatus) Lifi routes: No routes found")
          return
        }

        // Use the first route
        let selectedRoute = routes[0]
        self.logLifiRoutesResults(request: request, routes: routes, selectedRoute: selectedRoute)

        guard !selectedRoute.steps.isEmpty else {
          self.logger.error("Selected route has no steps")
          self.showStatusView(message: "\(self.failureStatus) Lifi routes: Route has no steps")
          return
        }

        // Process route steps sequentially
        let success = await processRouteStepsSequentially(
          steps: selectedRoute.steps,
          walletAddress: address,
          fromChainId: fromChainId,
          portal: portal
        )

        if success {
          self.logger.info("=== LiFi Routes Integration Example Complete ===")
          self.showStatusView(message: "\(self.successStatus) Lifi routes: All steps completed")
        } else {
          self.logger.error("Route execution failed")
          self.showStatusView(message: "\(self.failureStatus) Lifi routes: Execution failed")
        }
      } catch {
        self.logger.error("Lifi routes FAILED: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) Lifi routes: \(error.localizedDescription)")
      }
    }
  }

  /// Demonstrates the high-level `portal.trading.lifi.tradeAsset` bridging method, which
  /// encapsulates route discovery, sequential step execution (sign + confirm + poll status),
  /// in a single call.
  @IBAction func handleLifiTradeAsset() {
    guard let portal = portal else {
      self.logger.info("Portal is not initialized")
      return
    }

    Task {
      self.logger.info("=== LiFi Trade Asset (high-level) Example ===")
      do {
        let fromChainId = TradingConfig.fromChainId
        guard let address = await portal.getAddress(fromChainId) else {
          self.logger.error("Lifi tradeAsset FAILED: Could not get address for chain \(fromChainId)")
          self.showStatusView(message: "\(self.failureStatus) Lifi tradeAsset: Address not found")
          return
        }

        // LiFi /routes requires fromAmount in the token's smallest (base) units as an integer
        // string (must pass "isBigNumberish" validation), NOT a human-readable decimal like "0.1".
        // 0.1 MON (18 decimals) = 100000000000000000.
        let amountInBaseUnits = "100000000000000000"

        let params = LifiTradeAssetParams(
          fromChain: TradingConfig.fromChainId,
          toChain: TradingConfig.toChainId,
          fromToken: TradingConfig.fromToken,
          toToken: TradingConfig.toToken,
          amount: amountInBaseUnits,
          fromAddress: address,
          onProgress: { [weak self] status, data in
            self?.logger.info("[LiFi tradeAsset] \(status.rawValue) - step: \(data.stepIndex.map(String.init) ?? "-")/\(data.totalSteps.map(String.init) ?? "-"), txHash: \(data.txHash ?? "-")")
          }
        )

        let result = try await portal.trading.lifi.tradeAsset(params: params)

        self.logger.info("Lifi tradeAsset SUCCESS - executed \(result.hashes.count) step(s)")
        for (index, hash) in result.hashes.enumerated() {
          self.logger.info("  Step \(index + 1) tx: \(hash)")
        }
        self.showStatusView(message: "\(self.successStatus) Lifi tradeAsset: \(result.hashes.count) step(s) completed")
      } catch {
        self.logger.error("Lifi tradeAsset FAILED: \(error.localizedDescription)")
        self.showStatusView(message: "\(self.failureStatus) Lifi tradeAsset: \(error.localizedDescription)")
      }
    }
  }

  /// Process route steps sequentially, waiting for each to complete before starting the next
  /// - Parameters:
  ///   - steps: Array of route steps from LiFi routes response
  ///   - walletAddress: User's wallet address
  ///   - fromChainId: Source chain in CAIP-2 format
  ///   - portal: The Portal instance
  /// - Returns: True if all steps completed successfully
  private func processRouteStepsSequentially(
    steps: [LifiStep],
    walletAddress: String,
    fromChainId: String,
    portal: PortalProtocol
  ) async -> Bool {
    self.logRouteStepProcessingStart(totalSteps: steps.count)

    for (index, step) in steps.enumerated() {
      self.logRouteStepStart(stepIndex: index + 1, totalSteps: steps.count, step: step)

      do {
        // 1. Get transaction details for this step
        guard let stepWithTransaction = await getStepTransactionDetails(
          step: step,
          walletAddress: walletAddress,
          portal: portal
        ) else {
          self.logger.error("Failed to get transaction details for step \(index + 1)")
          return false
        }

        guard let transactionRequest = stepWithTransaction.transactionRequest else {
          self.logger.error("No transaction request available for step \(index + 1)")
          return false
        }

        // 2. Sign and submit the transaction
        let signResult = await signAndSubmitLifiTransaction(
          transactionRequest: transactionRequest,
          fromChainId: fromChainId,
          portal: portal
        )

        guard signResult.success, let txHash = signResult.txHash else {
          self.logger.error("Failed to sign/submit step \(index + 1)")
          return false
        }

        // 3. Poll for LiFi status completion (for cross-chain transfers)
        // Note: signAndSubmitLifiTransaction already waits for on-chain confirmation
        // For cross-chain transfers, we also poll LiFi status to check bridge completion
        let statusResult = await pollLiFiStatus(
          txHash: txHash,
          fromChain: fromChainId,
          portal: portal
        )

        if !statusResult.success {
          self.logger.error("Step \(index + 1) failed to complete in LiFi")
          return false
        }

        self.logRouteStepCompletion(stepIndex: index + 1, lifiExplorerLink: statusResult.lifiExplorerLink)
      } catch {
        self.logger.error("Error processing step \(index + 1): \(error.localizedDescription)")
        return false
      }
    }

    self.logger.info("All route steps processed successfully!")
    return true
  }

  /// Gets transaction details for a specific route step
  /// - Parameters:
  ///   - step: Route step object from LiFi routes response
  ///   - walletAddress: User's wallet address
  ///   - portal: The Portal instance
  /// - Returns: Step with transaction request populated, or nil if failed
  private func getStepTransactionDetails(
    step: LifiStep,
    walletAddress _: String,
    portal: PortalProtocol
  ) async -> LifiStep? {
    self.logStepTransactionDetailsRequest(step: step)

    do {
      // Create step request - the API will populate addresses
      let stepRequest = step as LifiStepTransactionRequest

      let response = try await portal.trading.lifi.getRouteStep(request: stepRequest)

      // Handle success response
      guard let rawResponse = response.data?.rawResponse else {
        self.logger.error("Lifi step transaction details FAILED: \(response.error ?? "Unknown error")")
        return nil
      }

      guard let transactionRequest = rawResponse.transactionRequest else {
        self.logger.error("No transactionRequest found in step details response")
        return nil
      }

      self.logStepTransactionDetailsResponse(step: rawResponse)
      return rawResponse
    } catch {
      self.logger.error("Error getting step transaction details: \(error.localizedDescription)")
      return nil
    }
  }

  /// Polls the LiFi status endpoint until bridge/swap completes or times out
  /// - Parameters:
  ///   - txHash: Transaction hash from the signed transaction
  ///   - fromChain: Source chain in CAIP-2 format
  ///   - portal: The Portal instance
  ///   - maxAttempts: Maximum number of polling attempts (default: 300)
  ///   - pollIntervalMs: Milliseconds between polls (default: 2000)
  ///   - timeoutSeconds: Overall timeout in seconds (default: 600)
  /// - Returns: Tuple with success status, transaction ID, and LiFi explorer link
  private func pollLiFiStatus(
    txHash: String,
    fromChain: String,
    portal: PortalProtocol,
    maxAttempts: Int = 300,
    pollIntervalMs: Int = 2000,
    timeoutSeconds: Int = 600
  ) async -> (success: Bool, txId: String?, lifiExplorerLink: String?) {
    self.logLiFiStatusPollingStart(txHash: txHash, fromChain: fromChain)
    let startTime = Date()
    var attempt = 0

    while attempt < maxAttempts {
      attempt += 1

      // Check timeout
      if Date().timeIntervalSince(startTime) > Double(timeoutSeconds) {
        self.logger.error("Timeout after \(timeoutSeconds) seconds waiting for LiFi bridge/swap completion")
        return (false, nil, nil)
      }

      do {
        let statusRequest = LifiStatusRequest(
          txHash: txHash,
          fromChain: fromChain
        )

        let statusResponse = try await portal.trading.lifi.getStatus(request: statusRequest)

        // Handle success response
        guard let rawResponse = statusResponse.data?.rawResponse else {
          self.logger.error("Lifi status FAILED: \(statusResponse.error ?? "Unknown error")")
          // Continue polling on error
          try? await Task.sleep(nanoseconds: UInt64(pollIntervalMs) * 1_000_000)
          continue
        }

        let txId = rawResponse.transactionId
        let lifiExplorerLink = rawResponse.lifiExplorerLink

        self.logLiFiStatusPollingUpdate(
          attempt: attempt,
          maxAttempts: maxAttempts,
          txId: txId,
          status: rawResponse.status
        )

        // Check if transfer is complete
        if rawResponse.status == .done {
          self.logLiFiStatusPollingComplete(txId: txId, lifiExplorerLink: lifiExplorerLink)
          return (true, txId, lifiExplorerLink)
        } else if rawResponse.status == .failed {
          self.logger.error("LiFi transfer failed")
          return (false, txId, lifiExplorerLink)
        }

      } catch {
        self.logger.warning("Warning: Error during status poll (attempt \(attempt)): \(error.localizedDescription)")
        // Continue polling on network errors
      }

      // Wait before next poll
      try? await Task.sleep(nanoseconds: UInt64(pollIntervalMs) * 1_000_000)
    }

    // Max attempts reached
    self.logger.error("Max polling attempts (\(maxAttempts)) reached without completion")
    return (false, nil, nil)
  }
}

// MARK: - LifiHelper Functions

@available(iOS 16.0, *)
extension ViewController {
  private func logLifiQuoteResults(request: LifiQuoteRequest, response: LifiStep) {
    self.logger.info("=== Lifi Quote Results ===")
    self.logger.info("Request: fromChain=\(request.fromChain), toChain=\(request.toChain)")
    self.logger.info("Request: fromToken=\(request.fromToken), toToken=\(request.toToken)")
    self.logger.info("Request: fromAmount=\(request.fromAmount)")
    self.logger.info("Request: fromAddress=\(request.fromAddress)")

    self.logger.info("Response ID: \(response.id)")
    self.logger.info("Response Type: \(response.type.rawValue)")
    self.logger.info("Response Tool: \(response.tool)")

    if let estimate = response.estimate {
      self.logger.info("Estimate: fromAmount=\(estimate.fromAmount), toAmount=\(estimate.toAmount)")
      self.logger.info("Estimate: toAmountMin=\(estimate.toAmountMin)")
      self.logger.info("Estimate: executionDuration=\(estimate.executionDuration)s")
      if let fromAmountUSD = estimate.fromAmountUSD {
        self.logger.info("Estimate: fromAmountUSD=\(fromAmountUSD)")
      }
      if let toAmountUSD = estimate.toAmountUSD {
        self.logger.info("Estimate: toAmountUSD=\(toAmountUSD)")
      }
    }

    if let gasCostUSD = response.gasCostUSD {
      self.logger.info("Gas Cost USD: \(gasCostUSD)")
    }

    if response.transactionRequest != nil {
      self.logger.info("Transaction Request: Available (ready to sign)")
    } else {
      self.logger.info("Transaction Request: Not available")
    }

    if let transactionId = response.transactionId {
      self.logger.info("Transaction ID: \(transactionId)")
    }
  }

  private func logLifiRoutesRequest(request: LifiRoutesRequest, walletAddress: String) {
    self.logger.info("Wallet address: \(walletAddress)")
    self.logger.info("--- Step 1: Requesting LiFi routes ---")
    self.logger.info("Route parameters: \(request.fromChainId) -> \(request.toChainId)")
    self.logger.info("Token swap: \(request.fromTokenAddress) -> \(request.toTokenAddress)")
    self.logger.info("Amount: \(request.fromAmount) wei")
  }

  private func logLifiRoutesResults(request _: LifiRoutesRequest, routes: [LifiRoute], selectedRoute: LifiRoute) {
    self.logger.info("Routes received successfully!")
    self.logger.info("Total routes available: \(routes.count)")

    self.logger.info("Selected route: \(selectedRoute.id)")
    self.logger.info("  From: \(selectedRoute.fromAmountUSD) USD (\(selectedRoute.fromToken.symbol))")
    self.logger.info("  To: \(selectedRoute.toAmountUSD) USD (\(selectedRoute.toToken.symbol))")
    self.logger.info("  Steps: \(selectedRoute.steps.count)")
    if let tags = selectedRoute.tags {
      self.logger.info("  Tags: \(tags.joined(separator: ", "))")
    }
    if let gasCostUSD = selectedRoute.gasCostUSD {
      self.logger.info("  Gas Cost USD: \(gasCostUSD)")
    }
  }

  private func logRouteStepProcessingStart(totalSteps: Int) {
    self.logger.info("--- Step 2: Processing route steps ---")
    self.logger.info("Processing \(totalSteps) route step(s) sequentially...")
  }

  private func logRouteStepStart(stepIndex: Int, totalSteps: Int, step: LifiStep) {
    self.logger.info("--- Step \(stepIndex)/\(totalSteps): \(step.tool) ---")
    self.logger.info("Step ID: \(step.id)")
    self.logger.info("Step Type: \(step.type.rawValue)")
  }

  private func logRouteStepCompletion(stepIndex: Int, lifiExplorerLink: String?) {
    self.logger.info("Step \(stepIndex) completed successfully!")
    if let explorerLink = lifiExplorerLink {
      self.logger.info("LiFi Explorer: \(explorerLink)")
    }
  }

  private func logStepTransactionDetailsRequest(step: LifiStep) {
    self.logger.info("Getting transaction details for step: \(step.id) (\(step.tool))")
  }

  private func logStepTransactionDetailsResponse(step: LifiStep) {
    self.logger.info("Step transaction details received")
    if let estimate = step.estimate {
      self.logger.info("Estimate: fromAmount=\(estimate.fromAmount), toAmount=\(estimate.toAmount)")
      if let fromAmountUSD = estimate.fromAmountUSD {
        self.logger.info("Estimate: fromAmountUSD=\(fromAmountUSD)")
      }
      if let toAmountUSD = estimate.toAmountUSD {
        self.logger.info("Estimate: toAmountUSD=\(toAmountUSD)")
      }
    }
    if step.transactionRequest != nil {
      self.logger.info("Transaction Request: Available (ready to sign)")
    }
  }

  private func logLiFiStatusPollingStart(txHash: String, fromChain: String) {
    self.logger.info("Polling LiFi status...")
    self.logger.info("Transaction Hash: \(txHash)")
    self.logger.info("From Chain: \(fromChain)")
  }

  private func logLiFiStatusPollingUpdate(attempt: Int, maxAttempts: Int, txId: String?, status: LifiTransferStatus) {
    self.logger.info("Polling LiFi status: \(txId ?? "N/A") (\(attempt)/\(maxAttempts))")
    self.logger.info("Status: \(status.rawValue)")
  }

  private func logLiFiStatusPollingComplete(txId: String?, lifiExplorerLink: String?) {
    self.logger.info("LiFi transfer completed successfully!")
    if let txId = txId {
      self.logger.info("Transaction ID: \(txId)")
    }
    if let explorerLink = lifiExplorerLink {
      self.logger.info("LiFi Explorer: \(explorerLink)")
    }
  }

  /// Signs and submits a Lifi transaction using the transactionRequest from the quote response.
  /// - Parameters:
  ///   - transactionRequest: The transaction request object from the Lifi quote response (AnyCodable)
  ///   - fromChainId: The chain ID in CAIP-2 format (e.g., "eip155:143")
  ///   - portal: The Portal instance
  /// - Returns: Tuple with success status and transaction hash (if successful)
  private func signAndSubmitLifiTransaction(
    transactionRequest: AnyCodable,
    fromChainId: String,
    portal: PortalProtocol
  ) async -> (success: Bool, txHash: String?) {
    do {
      self.logger.info("Processing Lifi transaction request...")

      // Extract transaction parameters from AnyCodable
      guard let txParams = transactionRequest.value as? [String: Any] else {
        self.logger.error("Failed to extract transaction parameters from transactionRequest")
        return (false, nil)
      }

      self.logger.info("Transaction params: \(txParams)")

      // Extract required fields
      guard let from = txParams["from"] as? String,
            let to = txParams["to"] as? String
      else {
        self.logger.error("Missing required 'from' or 'to' field in transaction request")
        return (false, nil)
      }

      // Extract value (convert hex string or number to hex string)
      var value = "0x0"
      if let valueString = txParams["value"] as? String {
        value = valueString
      } else if let valueInt = txParams["value"] as? Int {
        value = String(format: "0x%x", valueInt)
      }

      // Extract data
      let data = txParams["data"] as? String ?? ""

      // Extract gas limit and gas price for testing purposes
      let gasLimit = txParams["gasLimit"] as? String
      let gasPrice = txParams["gasPrice"] as? String

      // Create ETHTransactionParam from the parsed parameters
      var ethTransaction = ETHTransactionParam(
        from: from,
        to: to,
        value: value,
        data: data
      )

      // Set optional gas properties if available
      if let gasLimit = gasLimit {
        ethTransaction.maxFeePerGas = gasLimit
      }
      if let gasPrice = gasPrice {
        ethTransaction.gasPrice = gasPrice
      }

      self.logger.info("ETH Transaction created - from: \(from), to: \(to), value: \(value), gasLimit: \(gasLimit ?? "N/A"), gasPrice: \(gasPrice ?? "N/A")")

      // Sign and send the transaction using the fromChainId
      let sendTransactionResponse = try await portal.request(
        fromChainId,
        withMethod: .eth_sendTransaction,
        andParams: [ethTransaction]
      )

      if let txHash = sendTransactionResponse.result as? String {
        self.logger.info("Lifi transaction submitted successfully: \(txHash)")

        // Wait for transaction to be mined and confirmed
        self.logger.info("Waiting for transaction \(txHash) to be confirmed on-chain...")
        let confirmed = await waitForTransactionConfirmation(
          txHash: txHash,
          chainId: fromChainId,
          portal: portal
        )

        if confirmed {
          self.logger.info("✅ Lifi transaction \(txHash) confirmed on-chain")
          return (true, txHash)
        } else {
          self.logger.error("❌ Lifi transaction \(txHash) failed to be confirmed")
          return (false, txHash)
        }
      } else {
        self.logger.error("Failed to submit Lifi transaction: No result returned")
        return (false, nil)
      }

    } catch {
      self.logger.error("Exception during Lifi transaction signing/submission: \(error.localizedDescription)")
      return (false, nil)
    }
  }
}

// MARK: - FirebaseAuthDelegate

@available(iOS 16.0, *)
extension ViewController: FirebaseAuthDelegate {
  func firebaseAuthDidComplete(backup _: Bool) {
    self.updateUIComponents()
  }
}

// MARK: - Auth0AuthDelegate

@available(iOS 16.0, *)
extension ViewController: Auth0AuthDelegate {
  func auth0AuthDidComplete(backup _: Bool) {
    self.updateUIComponents()
  }
}
