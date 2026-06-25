//
//  Auth0AuthViewController.swift
//  SPM Example
//
//  Created for Auth0 BYO Auth E2E testing.
//
//  Unlike the Firebase screen (which uses the FirebaseAuth SDK), this screen has no
//  third-party dependency: it obtains an Auth0 ID token directly via the Resource
//  Owner Password Grant (ROPG) token endpoint. To use it, the tenant's Application
//  must have the "Password" grant enabled and a Default Directory connection set.
//
//  One-time Auth0 setup (done by you):
//   1. Create an Auth0 tenant + a Native Application — note the Domain and Client ID.
//   2. Register the provider in Portal (connect-api):
//        POST /api/v3/custodians/me/jwt-provider
//        { "provider": "auth0", "domain": "<domain>", "clientId": "<clientId>" }
//   3. Create a Database connection + a test user, enable the Password grant, and set
//      the tenant Default Directory so ROPG works.
//

import os.log
import PortalSwift
import UIKit

// MARK: - Auth0 Session (token source for Auth0Storage.getToken)

/// Holds the Auth0 configuration + credentials and mints ID tokens via ROPG.
/// `Auth0Storage` (registered in ViewController) reads tokens from `freshIdToken()`.
final class Auth0Session {
  static let shared = Auth0Session()
  private init() {}

  private(set) var domain: String?
  private(set) var clientId: String?
  private(set) var audience: String?
  private(set) var idToken: String?
  private var username: String?
  private var password: String?

  var isSignedIn: Bool { idToken != nil }

  func configure(domain: String, clientId: String, audience: String?) {
    self.domain = domain
    self.clientId = clientId
    self.audience = (audience?.isEmpty == false) ? audience : nil
  }

  @discardableResult
  func signIn(username: String, password: String) async throws -> String {
    self.username = username
    self.password = password
    let token = try await requestIdToken()
    self.idToken = token
    return token
  }

  func signOut() {
    idToken = nil
    username = nil
    password = nil
  }

  /// Returns a freshly minted ID token (re-running ROPG with the stored credentials so
  /// retry-on-401 works), falling back to the last token if credentials are unavailable.
  func freshIdToken() async throws -> String? {
    guard username != nil, password != nil else { return idToken }
    let token = try await requestIdToken()
    idToken = token
    return token
  }

  private func requestIdToken() async throws -> String {
    guard let domain, let clientId else {
      throw Auth0SessionError.notConfigured
    }
    guard let username, let password else {
      throw Auth0SessionError.missingCredentials
    }
    guard let url = URL(string: "https://\(domain)/oauth/token") else {
      throw URLError(.badURL)
    }

    var body: [String: Any] = [
      "grant_type": "password",
      "username": username,
      "password": password,
      "client_id": clientId,
      "scope": "openid profile email",
    ]
    if let audience { body["audience"] = audience }

    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)

    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
      let message = String(data: data, encoding: .utf8) ?? "unknown error"
      throw Auth0SessionError.tokenRequestFailed(message)
    }

    let decoded = try JSONDecoder().decode(Auth0TokenResponse.self, from: data)
    guard let idToken = decoded.idToken else {
      throw Auth0SessionError.missingIdToken
    }
    return idToken
  }
}

private struct Auth0TokenResponse: Decodable {
  let idToken: String?
  enum CodingKeys: String, CodingKey {
    case idToken = "id_token"
  }
}

enum Auth0SessionError: LocalizedError {
  case notConfigured
  case missingCredentials
  case missingIdToken
  case tokenRequestFailed(String)

  var errorDescription: String? {
    switch self {
    case .notConfigured:
      return "Auth0 is not configured. Enter your tenant domain and client ID."
    case .missingCredentials:
      return "Enter an Auth0 username and password."
    case .missingIdToken:
      return "Auth0 token response did not include an id_token. Ensure the 'openid' scope and Password grant are enabled."
    case .tokenRequestFailed(let message):
      return "Auth0 token request failed: \(message)"
    }
  }
}

// MARK: - Auth0 Auth View Controller

@available(iOS 16.0, *)
class Auth0AuthViewController: UIViewController {
  var portal: PortalProtocol?
  var user: UserResult?

  private let logger = Logger()
  private let requests = PortalRequests()

  private var isAuth0SignedIn: Bool { Auth0Session.shared.isSignedIn }

  // UI
  private let scrollView = UIScrollView()
  private let stack = UIStackView()
  private let domainField = UITextField()
  private let clientIdField = UITextField()
  private let audienceField = UITextField()
  private let emailField = UITextField()
  private let passwordField = UITextField()
  private let signInButton = UIButton(type: .system)
  private let signOutButton = UIButton(type: .system)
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

    // Section: Auth0 configuration
    stack.addArrangedSubview(makeSectionHeader("Auth0 Tenant"))

    configureField(domainField, placeholder: "Domain (e.g. my-tenant.us.auth0.com)", identifier: "auth0DomainField")
    stack.addArrangedSubview(domainField)

    configureField(clientIdField, placeholder: "Client ID", identifier: "auth0ClientIdField")
    stack.addArrangedSubview(clientIdField)

    configureField(audienceField, placeholder: "API Audience (optional)", identifier: "auth0AudienceField")
    stack.addArrangedSubview(audienceField)

    // Section: Auth0 sign in
    stack.addArrangedSubview(makeSectionHeader("Auth0 Authentication"))

    configureField(emailField, placeholder: "Username / Email", identifier: "auth0EmailField")
    emailField.keyboardType = .emailAddress
    stack.addArrangedSubview(emailField)

    configureField(passwordField, placeholder: "Password", identifier: "auth0PasswordField")
    passwordField.isSecureTextEntry = true
    stack.addArrangedSubview(passwordField)

    makePrimaryButton(signInButton, title: "Sign In", color: .systemBlue, action: #selector(handleSignIn))
    stack.addArrangedSubview(signInButton)

    makePrimaryButton(signOutButton, title: "Sign Out", color: .systemRed, action: #selector(handleSignOut))
    stack.addArrangedSubview(signOutButton)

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

    signInButton.isEnabled = !signedIn
    signInButton.alpha = signedIn ? 0.5 : 1.0
    signOutButton.isHidden = !signedIn
    [domainField, clientIdField, audienceField, emailField, passwordField].forEach {
      $0.isEnabled = !signedIn
    }

    Task {
      let walletExists = try await portal?.doesWalletExist(nil) ?? false
      let isOnDevice = (try? await portal?.isWalletOnDevice(nil)) ?? false
      let recoveryMethods = try await portal?.availableRecoveryMethods(nil) ?? []

      DispatchQueue.main.async {
        self.backupButton.isEnabled = signedIn && walletExists && isOnDevice
        self.backupButton.alpha = self.backupButton.isEnabled ? 1.0 : 0.5
        self.recoverButton.isEnabled = signedIn && recoveryMethods.contains(.Auth0)
        self.recoverButton.alpha = self.recoverButton.isEnabled ? 1.0 : 0.5
        self.ejectButton.isEnabled = signedIn && recoveryMethods.contains(.Auth0)
        self.ejectButton.alpha = self.ejectButton.isEnabled ? 1.0 : 0.5
      }
    }
  }

  // MARK: - Actions

  @objc private func dismissSelf() {
    dismiss(animated: true)
  }

  @objc private func handleSignIn() {
    guard let domain = domainField.text, !domain.isEmpty,
          let clientId = clientIdField.text, !clientId.isEmpty
    else {
      showResult("Enter Auth0 domain and client ID", success: false)
      return
    }
    guard let email = emailField.text, !email.isEmpty,
          let password = passwordField.text, !password.isEmpty
    else {
      showResult("Enter username and password", success: false)
      return
    }

    Auth0Session.shared.configure(domain: domain, clientId: clientId, audience: audienceField.text)

    startLoading()
    Task {
      do {
        _ = try await Auth0Session.shared.signIn(username: email, password: password)
        stopLoading()
        logger.debug("Auth0Auth.signIn - ✅ Signed in")
        showResult("Signed in to Auth0", success: true)
        updateUI()
      } catch {
        stopLoading()
        logger.error("Auth0Auth.signIn - ❌ \(error)")
        showResult("Sign-in failed: \(error.localizedDescription)", success: false)
      }
    }
  }

  @objc private func handleSignOut() {
    Auth0Session.shared.signOut()
    logger.debug("Auth0Auth.signOut - ✅ Signed out")
    showResult("Signed out", success: true)
    updateUI()
  }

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

        let (cipherText, storageCallback) = try await portal.backupWallet(.Auth0) { [weak self] status in
          self?.logger.debug("Auth0Auth.backup - Progress: \(status.status.rawValue), done: \(status.done)")
        }

        let backupWithPortal = client.environment?.backupWithPortalEnabled ?? false

        if !backupWithPortal {
          guard let url = URL(string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/cipher-text") else {
            throw URLError(.badURL)
          }
          let payload = [
            "backupMethod": BackupMethods.Auth0.rawValue,
            "cipherText": cipherText,
          ]

          struct ResponseType: Decodable {
            let message: String?
          }

          let request = PortalAPIRequest(url: url, method: .post, payload: payload)
          _ = try await requests.execute(request: request, mappingInResponse: ResponseType.self)
        }

        try await storageCallback()

        stopLoading()
        showResult("Auth0 backup complete!", success: true)
        logger.debug("Auth0Auth.backup - ✅ Complete")
        updateUI()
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

        let backupWithPortal = client.environment?.backupWithPortalEnabled ?? false

        if !backupWithPortal {
          guard let url = URL(string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/cipher-text/fetch?backupMethod=\(BackupMethods.Auth0.rawValue)") else {
            throw URLError(.badURL)
          }
          let request = PortalAPIRequest(url: url)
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
        updateUI()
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
          let cipherTextRequest = PortalAPIRequest(url: cipherTextUrl)
          let cipherTextResponse = try await requests.execute(request: cipherTextRequest, mappingInResponse: CipherTextResult.self)
          cipherText = cipherTextResponse.cipherText

          guard let organizationBackupShareUrl = URL(
            string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/org-share/fetch?backupMethod=\(BackupMethods.Auth0.rawValue)-SECP256K1"
          ) else {
            throw URLError(.badURL)
          }
          let organizationBackupShareRequest = PortalAPIRequest(url: organizationBackupShareUrl)
          let organizationBackupShareResponse = try await requests.execute(request: organizationBackupShareRequest, mappingInResponse: OrgShareResult.self)
          organizationShare = organizationBackupShareResponse.orgShare

          // Try to get Solana org share
          guard let organizationSolanaBackupShareUrl = URL(
            string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/org-share/fetch?backupMethod=\(BackupMethods.Auth0.rawValue)-ED25519"
          ) else {
            throw URLError(.badURL)
          }
          let organizationSolanaBackupShareRequest = PortalAPIRequest(url: organizationSolanaBackupShareUrl)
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

          let prepareEjectRequest = PortalAPIRequest(url: prepareEjectUrl, method: .post, payload: ["walletId": walletId])
          let prepareEjectResponse = try await requests.execute(request: prepareEjectRequest, mappingInResponse: String.self)
          self.logger.debug("Auth0Auth.eject - Ethereum wallet ejectable until \(prepareEjectResponse)")

          if let walletIdEd25519 {
            let prepareEjectEd25519Request = PortalAPIRequest(url: prepareEjectUrl, method: .post, payload: ["walletId": walletIdEd25519])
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

  private func configureField(_ field: UITextField, placeholder: String, identifier: String) {
    field.placeholder = placeholder
    field.borderStyle = .roundedRect
    field.autocapitalizationType = .none
    field.autocorrectionType = .no
    field.accessibilityIdentifier = identifier
  }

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
