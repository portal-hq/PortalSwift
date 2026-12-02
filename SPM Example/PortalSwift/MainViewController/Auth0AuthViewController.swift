//
//  Auth0AuthViewController.swift
//  SPM Example
//
//  Auth0 BYO Auth E2E testing screen.
//
//  Uses the official Auth0.swift SDK (Web Auth / Universal Login) to obtain an
//  Auth0 ID token, stored in the Keychain via CredentialsManager. The Portal
//  Auth0 backup method reads a fresh ID token from Auth0Session.freshIdToken().
//
//  One-time setup:
//   1. Create an Auth0 tenant + a Native application; put its Domain + Client ID
//      into Auth0.plist (next to this file).
//   2. Register the custom-scheme callback in the Auth0 application's Allowed
//      Callback URLs + Logout URLs:  {bundleId}://{domain}/ios/{bundleId}/callback
//   3. Register the provider in Portal (connect-api):
//        POST /api/v3/custodians/me/jwt-provider
//        { "provider": "auth0", "domain": "<domain>", "clientId": "<clientId>" }
//

import Auth0
import os.log
import PortalSwift
import UIKit

// MARK: - Auth0 Session (token source for Auth0Storage.getToken)

/// Wraps Auth0.swift Web Auth + CredentialsManager. The Portal Auth0 backup
/// method (registered in ViewController) reads fresh ID tokens from `freshIdToken()`.
/// Domain and Client ID are read automatically from Auth0.plist by the SDK.
final class Auth0Session {
  static let shared = Auth0Session()

  private let credentialsManager = CredentialsManager(authentication: Auth0.authentication())

  private init() {}

  /// True if we hold credentials that can produce a (renewable) ID token.
  var isSignedIn: Bool { credentialsManager.canRenew() || credentialsManager.hasValid() }

  /// Universal Login via the system browser. Requests `offline_access` so the
  /// CredentialsManager can silently renew the ID token later.
  func login() async throws {
    let credentials = try await Auth0
      .webAuth()
      .scope("openid profile email offline_access")
      .start()
    _ = credentialsManager.store(credentials: credentials)
  }

  func logout() async throws {
    try await Auth0.webAuth().clearSession()
    _ = credentialsManager.clear()
  }

  /// Returns a freshly renewed Auth0 ID token for Auth0Storage.getToken whenever a
  /// refresh token is available (falling back to cached credentials otherwise) so 401
  /// retries never resend a stale ID token. Returns nil when not signed in.
  func freshIdToken() async throws -> String? {
    guard isSignedIn else { return nil }
    if credentialsManager.canRenew() {
      let credentials = try await credentialsManager.renew()
      return credentials.idToken
    }
    let credentials = try await credentialsManager.credentials()
    return credentials.idToken
  }
}

// MARK: - Auth0 Auth Delegate

@available(iOS 16.0, *)
protocol Auth0AuthDelegate: AnyObject {
  func auth0AuthDidComplete(backup: Bool)
}

// MARK: - Auth0 Auth View Controller

@available(iOS 16.0, *)
class Auth0AuthViewController: UIViewController {
  weak var delegate: Auth0AuthDelegate?
  var portal: PortalProtocol?
  var user: UserResult?

  /// Which credential the presenting screen built `portal` from.
  ///
  /// Mirrors `FirebaseAuthViewController`: a Client Auth session synthesizes a blank-key
  /// `UserResult`, so `credentialSource` is passed in rather than re-derived to keep Eject
  /// availability consistent with the main screen.
  var credentialSource: PortalCredentialSource?

  private let logger = Logger()
  private let requests = PortalRequests()

  private var isAuth0SignedIn: Bool { Auth0Session.shared.isSignedIn }

  // UI
  private let scrollView = UIScrollView()
  private let stack = UIStackView()
  private let loginButton = UIButton(type: .system)
  private let logoutButton = UIButton(type: .system)
  private let statusLabel = UILabel()
  private let backupButton = UIButton(type: .system)
  private let recoverButton = UIButton(type: .system)
  private let ejectButton = UIButton(type: .system)
  private let resultLabel = UILabel()
  private let activityIndicator = UIActivityIndicatorView(style: .large)
  private let overlayView = UIView()

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    title = "Auth0 BYO Auth"

    navigationItem.leftBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .close,
      target: self,
      action: #selector(dismissSelf)
    )

    setupUI()
    updateUI()
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if isBeingDismissed || navigationController?.isBeingDismissed == true {
      delegate?.auth0AuthDidComplete(backup: false)
    }
  }

  // MARK: - UI Setup

  private func setupUI() {
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scrollView)
    NSLayoutConstraint.activate([
      scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])

    stack.axis = .vertical
    stack.spacing = 12
    stack.translatesAutoresizingMaskIntoConstraints = false
    scrollView.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 20),
      stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 20),
      stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -20),
      stack.bottomAnchor.constraint(lessThanOrEqualTo: scrollView.bottomAnchor, constant: -20),
    ])

    // Section: Auth0 sign in (Universal Login)
    stack.addArrangedSubview(makeSectionHeader("Auth0 Authentication"))

    makePrimaryButton(loginButton, title: "Log in with Auth0", color: .systemBlue, action: #selector(handleLogin))
    stack.addArrangedSubview(loginButton)

    makePrimaryButton(logoutButton, title: "Log out", color: .systemRed, action: #selector(handleLogout))
    stack.addArrangedSubview(logoutButton)

    statusLabel.text = "Not signed in"
    statusLabel.textAlignment = .center
    statusLabel.font = .systemFont(ofSize: 14)
    statusLabel.textColor = .secondaryLabel
    stack.addArrangedSubview(statusLabel)

    stack.addArrangedSubview(makeSeparator())

    // Section: Backup & Recover
    stack.addArrangedSubview(makeSectionHeader("Auth0 Backup & Recover"))

    makePrimaryButton(backupButton, title: "Auth0 Backup", color: .systemOrange, action: #selector(handleBackup))
    stack.addArrangedSubview(backupButton)

    makePrimaryButton(recoverButton, title: "Auth0 Recover", color: .systemPurple, action: #selector(handleRecover))
    stack.addArrangedSubview(recoverButton)

    makePrimaryButton(ejectButton, title: "Auth0 Eject", color: .systemRed, action: #selector(handleEject))
    stack.addArrangedSubview(ejectButton)

    stack.addArrangedSubview(makeSeparator())

    resultLabel.text = ""
    resultLabel.textAlignment = .center
    resultLabel.font = .systemFont(ofSize: 13)
    resultLabel.numberOfLines = 0
    stack.addArrangedSubview(resultLabel)

    // Loading overlay
    overlayView.backgroundColor = UIColor.black.withAlphaComponent(0.25)
    overlayView.isHidden = true
    overlayView.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(overlayView)
    NSLayoutConstraint.activate([
      overlayView.topAnchor.constraint(equalTo: view.topAnchor),
      overlayView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      overlayView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      overlayView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])

    activityIndicator.hidesWhenStopped = true
    activityIndicator.color = .systemBlue
    activityIndicator.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(activityIndicator)
    NSLayoutConstraint.activate([
      activityIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      activityIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
  }

  // MARK: - UI State

  private func updateUI() {
    let signedIn = isAuth0SignedIn
    statusLabel.text = signedIn ? "Signed in to Auth0" : "Not signed in"
    statusLabel.textColor = signedIn ? .systemGreen : .secondaryLabel

    loginButton.isEnabled = !signedIn
    loginButton.alpha = signedIn ? 0.5 : 1.0
    logoutButton.isHidden = !signedIn

    Task {
      let walletExists = try await portal?.doesWalletExist(nil) ?? false
      let isOnDevice = (try? await portal?.isWalletOnDevice(nil)) ?? false
      let recoveryMethods = try await portal?.availableRecoveryMethods(nil) ?? []

      DispatchQueue.main.async {
        self.backupButton.isEnabled = signedIn && walletExists && isOnDevice
        self.backupButton.alpha = self.backupButton.isEnabled ? 1.0 : 0.5
        self.recoverButton.isEnabled = signedIn && recoveryMethods.contains(.Auth0)
        self.recoverButton.alpha = self.recoverButton.isEnabled ? 1.0 : 0.5
        // Eject needs the org share and `prepare-eject`, both custodian-only — see
        // `canEjectWallet`. A Client Auth session can reach neither.
        self.ejectButton.isEnabled = signedIn && recoveryMethods.contains(.Auth0) && canEjectWallet(self.credentialSource)
        self.ejectButton.alpha = self.ejectButton.isEnabled ? 1.0 : 0.5
      }
    }
  }

  // MARK: - Auth Actions

  @objc private func dismissSelf() {
    dismiss(animated: true)
  }

  @objc private func handleLogin() {
    startLoading()
    Task {
      do {
        try await Auth0Session.shared.login()
        stopLoading()
        logger.debug("Auth0Auth.login - ✅ Signed in")
        showResult("Signed in to Auth0", success: true)
        updateUI()
      } catch let error as WebAuthError where error == .userCancelled {
        stopLoading()
      } catch {
        stopLoading()
        logger.error("Auth0Auth.login - ❌ \(error)")
        showResult("Login failed: \(error.localizedDescription)", success: false)
      }
    }
  }

  @objc private func handleLogout() {
    startLoading()
    Task {
      do {
        try await Auth0Session.shared.logout()
        stopLoading()
        logger.debug("Auth0Auth.logout - ✅ Signed out")
        showResult("Signed out", success: true)
        updateUI()
      } catch let error as WebAuthError where error == .userCancelled {
        stopLoading()
        updateUI()
      } catch {
        stopLoading()
        logger.error("Auth0Auth.logout - ❌ \(error)")
        showResult("Logout failed: \(error.localizedDescription)", success: false)
        updateUI()
      }
    }
  }

  // MARK: - Backup / Recover / Eject

  @objc private func handleBackup() {
    Task {
      do {
        guard let portal else { throw PortalExampleAppError.portalNotInitialized() }
        guard let user else { throw PortalExampleAppError.userNotLoggedIn() }
        guard isAuth0SignedIn else {
          showResult("Sign into Auth0 first", success: false)
          return
        }
        guard let config = Settings.shared.portalConfig.appConfig else {
          throw PortalExampleAppError.configurationNotSet()
        }
        guard let client = try await portal.client else {
          throw PortalExampleAppError.clientInformationUnavailable()
        }

        startLoading()
        logger.debug("Auth0Auth.backup - Starting...")

        // Resolved BEFORE the MPC backup: `backupWallet` registers a backup share pair as it runs,
        // so finding out afterwards that the ciphertext has nowhere to go orphans that pair.
        let storage = try resolveBackupShareStorage(
          exchangeUserId: user.exchangeUserId,
          isBackupWithPortalEnabled: client.environment?.backupWithPortalEnabled ?? false,
          isBuiltWithBackupWithPortal: Settings.shared.isBuiltWithBackupWithPortal
        )

        let (cipherText, storageCallback) = try await portal.backupWallet(.Auth0) { [weak self] status in
          self?.logger.debug("Auth0Auth.backup - Progress: \(status.status.rawValue), done: \(status.done)")
        }

        if case let .custodian(exchangeUserId) = storage {
          guard let url = URL(string: "\(config.custodianServerUrl)/mobile/\(exchangeUserId)/cipher-text") else {
            throw URLError(.badURL)
          }
          let payload = [
            "backupMethod": BackupMethods.Auth0.rawValue,
            "cipherText": cipherText,
          ]

          struct ResponseType: Decodable {
            let message: String?
          }

          let request = PortalAPIRequest.custodian(url: url, method: .post, payload: payload)
          _ = try await requests.execute(request: request, mappingInResponse: ResponseType.self)
        }

        try await storageCallback()

        stopLoading()
        showResult("Auth0 backup complete!", success: true)
        logger.debug("Auth0Auth.backup - ✅ Complete")
        delegate?.auth0AuthDidComplete(backup: true)
        updateUI()
      } catch let error as NoBackupShareStorageError {
        // Nothing ran, so there is no backup share pair to report a failure for.
        stopLoading()
        logger.error("Auth0Auth.backup - ❌ \(error.localizedDescription)")
        showResult(error.localizedDescription, success: false)
      } catch {
        stopLoading()
        logger.error("Auth0Auth.backup - ❌ \(error)")
        showResult("Backup failed: \(error)", success: false)
      }
    }
  }

  @objc private func handleRecover() {
    Task {
      do {
        guard let portal else { throw PortalExampleAppError.portalNotInitialized() }
        guard let user else { throw PortalExampleAppError.userNotLoggedIn() }
        guard isAuth0SignedIn else {
          showResult("Sign into Auth0 first", success: false)
          return
        }
        guard let config = Settings.shared.portalConfig.appConfig else {
          throw PortalExampleAppError.configurationNotSet()
        }

        startLoading()
        logger.debug("Auth0Auth.recover - Starting...")

        var cipherText: String? = nil

        guard let client = try await portal.client else {
          throw PortalExampleAppError.clientInformationUnavailable()
        }

        let storage = try resolveBackupShareStorage(
          exchangeUserId: user.exchangeUserId,
          isBackupWithPortalEnabled: client.environment?.backupWithPortalEnabled ?? false,
          isBuiltWithBackupWithPortal: Settings.shared.isBuiltWithBackupWithPortal
        )

        if let path = custodianCipherTextFetchPath(for: storage, backupMethod: .Auth0) {
          guard let url = URL(string: "\(config.custodianServerUrl)\(path)") else {
            throw URLError(.badURL)
          }
          let request = PortalAPIRequest.custodian(url: url)
          let response = try await requests.execute(request: request, mappingInResponse: CipherTextResult.self)
          cipherText = response.cipherText
        }

        let (ethereum, solana) = try await portal.recoverWallet(.Auth0, withCipherText: cipherText) { [weak self] status in
          self?.logger.debug("Auth0Auth.recover - Progress: \(status.status.rawValue), done: \(status.done)")
        }

        stopLoading()
        let msg = "Recovered! ETH: \(ethereum)\nSOL: \(solana ?? "N/A")"
        showResult(msg, success: true)
        logger.debug("Auth0Auth.recover - ✅ ETH: \(ethereum), SOL: \(solana ?? "N/A")")
        delegate?.auth0AuthDidComplete(backup: false)
        updateUI()
      } catch let error as NoBackupShareStorageError {
        // Refused before `recoverWallet`, so nothing on the device or at Portal changed.
        stopLoading()
        logger.error("Auth0Auth.recover - ❌ \(error.localizedDescription)")
        showResult(error.localizedDescription, success: false)
      } catch {
        stopLoading()
        logger.error("Auth0Auth.recover - ❌ \(error)")
        showResult("Recover failed: \(error)", success: false)
      }
    }
  }

  @objc private func handleEject() {
    Task {
      do {
        // The button is already disabled for a session; this is the second line of defence, so the
        // custodian-only routes below cannot be reached by a credential that has no exchange user.
        guard canEjectWallet(self.credentialSource) else {
          throw PortalExampleAppError.ejectUnavailableForSession()
        }
        guard let portal else { throw PortalExampleAppError.portalNotInitialized() }
        guard let user else { throw PortalExampleAppError.userNotLoggedIn() }
        guard isAuth0SignedIn else {
          showResult("Sign into Auth0 first", success: false)
          return
        }
        guard let config = Settings.shared.portalConfig.appConfig else {
          throw PortalExampleAppError.configurationNotSet()
        }
        guard let client = try await portal.client else {
          throw PortalExampleAppError.clientInformationUnavailable()
        }

        startLoading()
        logger.debug("Auth0Auth.eject - Starting...")

        var cipherText: String? = nil
        var organizationShare: String? = nil
        var organizationSolanaShare: String? = nil

        let backupWithPortal = client.environment?.backupWithPortalEnabled ?? false

        if !backupWithPortal {
          // Self-managed: fetch cipher text and org shares from custodian server
          guard let cipherTextUrl = URL(
            string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/cipher-text/fetch?backupMethod=\(BackupMethods.Auth0.rawValue)"
          ) else {
            throw URLError(.badURL)
          }
          let cipherTextRequest = PortalAPIRequest.custodian(url: cipherTextUrl)
          let cipherTextResponse = try await requests.execute(request: cipherTextRequest, mappingInResponse: CipherTextResult.self)
          cipherText = cipherTextResponse.cipherText

          guard let organizationBackupShareUrl = URL(
            string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/org-share/fetch?backupMethod=\(BackupMethods.Auth0.rawValue)-SECP256K1"
          ) else {
            throw URLError(.badURL)
          }
          let organizationBackupShareRequest = PortalAPIRequest.custodian(url: organizationBackupShareUrl)
          let organizationBackupShareResponse = try await requests.execute(request: organizationBackupShareRequest, mappingInResponse: OrgShareResult.self)
          organizationShare = organizationBackupShareResponse.orgShare

          // Try to get Solana org share
          guard let organizationSolanaBackupShareUrl = URL(
            string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/org-share/fetch?backupMethod=\(BackupMethods.Auth0.rawValue)-ED25519"
          ) else {
            throw URLError(.badURL)
          }
          let organizationSolanaBackupShareRequest = PortalAPIRequest.custodian(url: organizationSolanaBackupShareUrl)
          let organizationSolanaBackupShareResponse = try? await requests.execute(request: organizationSolanaBackupShareRequest, mappingInResponse: OrgShareResult.self)
          if let organizationSolanaBackupShareResponse {
            organizationSolanaShare = organizationSolanaBackupShareResponse.orgShare
          }
        } else {
          // Portal-managed: call prepare-eject for each wallet
          var walletId: String?
          var walletIdEd25519: String? = nil

          for wallet in client.wallets {
            if wallet.curve == .SECP256K1 {
              for backupSharePair in wallet.backupSharePairs {
                if backupSharePair.status == .completed, backupSharePair.backupMethod == .Auth0 {
                  walletId = wallet.id
                  break
                }
              }
            } else if wallet.curve == .ED25519 {
              for backupSharePair in wallet.backupSharePairs {
                if backupSharePair.status == .completed, backupSharePair.backupMethod == .Auth0 {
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
          self.logger.debug("Auth0Auth.eject - Ethereum wallet ejectable until \(prepareEjectResponse)")

          if let walletIdEd25519 {
            let prepareEjectEd25519Request = PortalAPIRequest.custodian(url: prepareEjectUrl, method: .post, payload: ["walletId": walletIdEd25519])
            let prepareEjectResponseEd25519 = try await requests.execute(request: prepareEjectEd25519Request, mappingInResponse: String.self)
            self.logger.debug("Auth0Auth.eject - Solana wallet ejectable until \(prepareEjectResponseEd25519)")
          }
        }

        let privateKeys = try await portal.ejectPrivateKeys(
          .Auth0,
          withCipherText: cipherText,
          andOrganizationBackupShare: organizationShare,
          andOrganizationSolanaBackupShare: organizationSolanaShare
        )

        stopLoading()

        var resultMessage = "Ejected private keys:\n"
        for (namespace, key) in privateKeys {
          resultMessage += "\(namespace): \(key)\n"
        }
        showResult(resultMessage, success: true)
        logger.debug("Auth0Auth.eject - ✅ Successfully ejected wallet")
        updateUI()
      } catch {
        stopLoading()
        logger.error("Auth0Auth.eject - ❌ \(error)")
        showResult("Eject failed: \(error)", success: false)
      }
    }
  }

  // MARK: - Helpers

  private func makePrimaryButton(_ button: UIButton, title: String, color: UIColor, action: Selector) {
    button.setTitle(title, for: .normal)
    button.titleLabel?.font = .boldSystemFont(ofSize: 16)
    button.backgroundColor = color
    button.setTitleColor(.white, for: .normal)
    button.layer.cornerRadius = 8
    button.heightAnchor.constraint(equalToConstant: 44).isActive = true
    button.addTarget(self, action: action, for: .touchUpInside)
  }

  private func makeSectionHeader(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = .boldSystemFont(ofSize: 18)
    label.textAlignment = .left
    return label
  }

  private func makeSeparator() -> UIView {
    let sep = UIView()
    sep.backgroundColor = .separator
    sep.heightAnchor.constraint(equalToConstant: 1).isActive = true
    return sep
  }

  private func showResult(_ message: String, success: Bool) {
    DispatchQueue.main.async {
      self.resultLabel.text = (success ? "✅ " : "❌ ") + message
      self.resultLabel.textColor = success ? .systemGreen : .systemRed
    }
  }

  private func startLoading() {
    DispatchQueue.main.async {
      self.overlayView.isHidden = false
      self.activityIndicator.startAnimating()
      self.view.isUserInteractionEnabled = false
      self.navigationItem.leftBarButtonItem?.isEnabled = false
    }
  }

  private func stopLoading() {
    DispatchQueue.main.async {
      self.overlayView.isHidden = true
      self.activityIndicator.stopAnimating()
      self.view.isUserInteractionEnabled = true
      self.navigationItem.leftBarButtonItem?.isEnabled = true
    }
  }
}
