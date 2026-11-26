//
//  Auth0Storage.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import Foundation

/// Responsible for CRUD actions for backup encryption keys stored via Auth0 authentication.
///
/// Auth0Storage uses a customer-provided `getToken` callback to obtain a fresh Auth0 ID token
/// and communicates with TBS (Trustless Backup Service) to store/retrieve encryption keys. It is
/// the Auth0 counterpart of `FirebaseStorage` and uses the same TBS endpoints, sending the token
/// via the generic `X-External-Token` header plus an `X-Backup-Method: auth0` discriminator.
///
/// Every TBS call carries two credentials: the Portal bearer, resolved from `credentials` per call,
/// and the Auth0 ID token. A single 401 is ambiguous — either token may have expired — so the
/// first one refreshes the Auth0 token, re-resolves the Portal bearer and retries once; only a
/// 401 that survives that retry implicates the Portal credential and is reported through the
/// credentials layer. This storage deliberately installs no 401 hook on its transport: the hook
/// would fire on the first, ambiguous 401 and invalidate a session that an Auth0 refresh would
/// have rescued.
///
/// ## Usage
/// ```swift
/// let portal = try Portal(clientApiKey, withRpcConfig: rpcConfig)
/// let credentialsManager = CredentialsManager(authentication: Auth0.authentication())
///
/// portal.registerBackupMethod(.Auth0, withStorage: Auth0Storage(
///   getToken: {
///     // Return a fresh Auth0 ID token (e.g. via Auth0.swift's CredentialsManager)
///     return try await credentialsManager.renew().idToken
///   }
/// ))
/// ```
public class Auth0Storage: Storage, PortalStorage {
  public weak var api: PortalApiProtocol?
  public let encryption: PortalEncryptionProtocol

  /// The Portal credential the TBS calls are authenticated with.
  ///
  /// Injected by `PortalMpc.registerBackupMethod(_:withStorage:)`; `nil` until then, which every
  /// operation reports as `Auth0StorageError.noApiKey`. Resolved per call and again before the
  /// 401 retry, never cached, so a session rotated between the two attempts is honoured and one
  /// invalidated in between fails with `.sessionInvalidated` instead of resending a dead bearer.
  var credentials: PortalCredentials?

  /// The raw Client API Key behind `credentials`, for callers that still assign one.
  ///
  /// The getter returns `""` for a session-backed credential rather than the session token, and
  /// `nil` when no credential is set. The setter wraps the key in `StaticCredentials` (or clears
  /// the credential for `nil`), so the historical `auth0Storage.apiKey = key` keeps working.
  @available(*, deprecated, message: "Not a reliable source of authentication — returns \"\" when Portal was constructed with credentials. Supply credentials to the SDK instead of reading this.")
  var apiKey: String? {
    get {
      self.credentials.map { PortalCredentialSupport.staticApiKey(of: $0) }
    }
    set {
      self.credentials = newValue.map { StaticCredentials($0) }
    }
  }

  /// The TBS host URL for external backup endpoints.
  let tbsHost: String

  /// The backup-method discriminator sent to TBS so it selects the Auth0 provider config.
  private let backupMethod = "auth0"

  /// Customer-provided callback that returns a fresh Auth0 ID token.
  private let getToken: () async throws -> String?

  private let logger = PortalLogger.shared

  /// HTTP request executor.
  private let requests: PortalRequestsProtocol

  /// Creates a new Auth0Storage instance.
  ///
  /// - Parameters:
  ///   - getToken: A callback that returns a fresh Auth0 ID token.
  ///     **Important:** This callback should return a freshly issued token so that
  ///     retry-on-401 works correctly when a previous token has expired. The token is
  ///     opaque to the SDK, so it cannot check that the callback refreshed: a 401 that
  ///     survives the retry is attributed to the Portal credential whether or not the
  ///     token changed. A callback that never refreshes therefore turns an expired Auth0
  ///     token into a spurious sign-out.
  ///   - tbsHost: The TBS host URL. Defaults to Portal's production TBS.
  ///   - encryption: The encryption implementation. Defaults to `PortalEncryption()`.
  ///   - requests: The HTTP request executor. Defaults to `PortalRequests()`.
  public init(
    getToken: @escaping () async throws -> String?,
    tbsHost: String = "backup.web.portalhq.io",
    encryption: PortalEncryptionProtocol? = nil,
    requests: PortalRequestsProtocol? = nil
  ) {
    self.getToken = getToken
    if tbsHost.hasPrefix("http://") || tbsHost.hasPrefix("https://") {
      self.tbsHost = tbsHost
    } else if tbsHost.hasPrefix("localhost") || tbsHost.hasPrefix("127.0.0.1") {
      self.tbsHost = "http://" + tbsHost
    } else {
      self.tbsHost = "https://" + tbsHost
    }
    self.encryption = encryption ?? PortalEncryption()
    self.requests = requests ?? PortalRequests()
  }

  // MARK: - PortalStorage Protocol

  public func decrypt(_ value: String, withKey: String) async throws -> String {
    return try await encryption.decrypt(value, withPrivateKey: withKey)
  }

  public func delete() async throws -> Bool {
    // Delete is not supported for Auth0 backup storage.
    throw Auth0StorageError.deleteNotSupported
  }

  public func encrypt(_ value: String) async throws -> EncryptData {
    return try await encryption.encrypt(value)
  }

  /// Reads the encryption key from TBS via GET /v1/backup/encrypt-key.
  ///
  /// Sends `Authorization: Bearer {portal_token}`, `X-External-Token: {auth0_id_token}`,
  /// and `X-Backup-Method: auth0` headers. The Portal bearer is resolved before the Auth0 token
  /// is requested. On a 401 the Auth0 token is refreshed, the Portal bearer re-resolved, and the
  /// request retried once; a second 401 reports the Portal credential and is rethrown as
  /// `PortalRequestsError.unauthorized`. A `PortalCredentialError` propagates as is; every other
  /// transport failure is wrapped in `Auth0StorageError.requestFailed`.
  ///
  /// - Returns: The encryption key string.
  public func read() async throws -> String {
    try await self.executeWithUnauthorizedRetry(operation: "read") { bearerToken, auth0Token in
      try await self.fetchEncryptionKey(bearerToken: bearerToken, auth0Token: auth0Token)
    }
  }

  /// Checks that both credentials this storage depends on can be produced, without calling TBS.
  ///
  /// Resolves the Portal bearer first (surfacing `.noApiKey` or a `PortalCredentialError`), then
  /// asks the host for an Auth0 token (surfacing `Auth0StorageError.tokenUnavailable` when no
  /// Auth0 user is signed in).
  public func validateOperations() async throws -> Bool {
    let credentials = try self.requireCredentials()
    _ = try PortalCredentialSupport.resolveToken(credentials)
    _ = try await self.obtainAuth0Token()
    return true
  }

  /// Writes the encryption key to TBS via PUT /v1/backup/encrypt-key.
  ///
  /// Sends `Authorization: Bearer {portal_token}`, `X-External-Token: {auth0_id_token}`,
  /// and `X-Backup-Method: auth0` headers, with the same resolve order, single 401 retry,
  /// reporting and error mapping as `read()`.
  ///
  /// - Parameter value: The encryption key to store.
  /// - Returns: `true` if the write succeeded.
  public func write(_ value: String) async throws -> Bool {
    try await self.executeWithUnauthorizedRetry(operation: "write") { bearerToken, auth0Token in
      try await self.storeEncryptionKey(value, bearerToken: bearerToken, auth0Token: auth0Token)
    }
  }

  // MARK: - Private Helpers

  /// Runs one TBS call with the credential handling every TBS operation shares.
  ///
  /// Order matters and is pinned by tests: the Portal bearer is resolved before the Auth0
  /// token so a dead session fails without a wasted round trip to the host's auth SDK. On the
  /// first 401 both tokens are obtained again — the bearer through a second
  /// `PortalCredentialSupport.resolveToken(_:)`, never the value captured before the first attempt — and the
  /// call is retried once. Only a 401 on that retry is attributed to the Portal credential and
  /// reported; the raw `PortalRequestsError.unauthorized` is rethrown so callers see the same
  /// error `PortalApi` would raise. `PortalCredentialError` and `Auth0StorageError` propagate
  /// unchanged; any other transport failure, on either attempt, is wrapped in `.requestFailed`.
  ///
  /// Whether the Auth0 token changed between the attempts is logged, never decided on. The
  /// token is opaque here, and sameness does not mean the host failed to refresh: an auth SDK's
  /// credentials manager may return the cached ID token until shortly before expiry, so a valid
  /// refresh call on a non-expiring token can hand back the same bytes. Refusing to report in
  /// that case would leave a genuinely revoked Portal session unreported for most of the token's
  /// lifetime — the exact failure the second-401 attribution exists to catch — and matches
  /// `FirebaseStorage` as well as the Android and React Native SDKs.
  private func executeWithUnauthorizedRetry<Response>(
    operation: String,
    _ perform: (_ bearerToken: String, _ auth0Token: String) async throws -> Response
  ) async throws -> Response {
    let credentials = try self.requireCredentials()
    let bearerToken = try PortalCredentialSupport.resolveToken(credentials)
    let auth0Token = try await self.obtainAuth0Token()

    do {
      return try await perform(bearerToken, auth0Token)
    } catch PortalRequestsError.unauthorized {
      self.logger.info("Auth0Storage.\(operation)() - TBS rejected the request with 401. Refreshing the Auth0 token and retrying once.")
    } catch {
      throw Auth0StorageError.requestFailed(underlying: error)
    }

    // Same order as the first attempt: the bearer first, so a session that died under another
    // request's 401 fails here without a wasted (and possibly network-bound) refresh at the host.
    let refreshedBearerToken = try PortalCredentialSupport.resolveToken(credentials)
    let refreshedAuth0Token = try await self.obtainAuth0Token()

    do {
      return try await perform(refreshedBearerToken, refreshedAuth0Token)
    } catch PortalRequestsError.unauthorized {
      if refreshedAuth0Token == auth0Token {
        // Worth a line for the integrator, not a different outcome (see the method doc): the
        // same bytes are what a cached credentials manager returns too when the token is not near expiry.
        self.logger.warn("Auth0Storage.\(operation)() - The Auth0 ID token did not change on refresh. If getToken() does not return a freshly issued token, an expired Auth0 token is indistinguishable from a rejected Portal session here.")
      }
      // Attributed to the bearer the retry carried: a credential that rotated again while the
      // retry was in flight is not invalidated for the old bearer's rejection.
      self.logger.error("Auth0Storage.\(operation)() - TBS rejected the retried request with 401. Reporting the Portal credential as unauthorized.")
      PortalCredentialSupport.reportUnauthorizedAndLog(credentials, rejectedToken: refreshedBearerToken, context: "Auth0Storage.\(operation)")
      throw PortalRequestsError.unauthorized
    } catch {
      throw Auth0StorageError.requestFailed(underlying: error)
    }
  }

  /// The injected credential, or the historical `.noApiKey` error when none has been set.
  private func requireCredentials() throws -> PortalCredentials {
    guard let credentials = self.credentials else {
      throw Auth0StorageError.noApiKey
    }
    return credentials
  }

  /// Obtains an Auth0 ID token from the customer's callback.
  private func obtainAuth0Token() async throws -> String {
    guard let token = try await getToken() else {
      throw Auth0StorageError.tokenUnavailable
    }
    return token
  }

  /// Sets the external-auth headers (token + backup-method discriminator) on a request.
  private func applyExternalAuthHeaders(_ request: PortalAPIRequest, auth0Token: String) {
    request.headers["X-External-Token"] = auth0Token
    request.headers["X-Backup-Method"] = backupMethod
  }

  /// Fetches the encryption key from TBS.
  private func fetchEncryptionKey(bearerToken: String, auth0Token: String) async throws -> String {
    guard let url = URL(string: "\(tbsHost)/v1/backup/encrypt-key") else {
      throw URLError(.badURL)
    }

    let request = PortalAPIRequest(url: url, method: .get, bearerToken: bearerToken)
    applyExternalAuthHeaders(request, auth0Token: auth0Token)

    let response = try await requests.execute(
      request: request,
      mappingInResponse: Auth0EncryptionKeyResponse.self
    )

    return response.encryptionKey
  }

  /// Stores the encryption key to TBS.
  private func storeEncryptionKey(_ key: String, bearerToken: String, auth0Token: String) async throws -> Bool {
    guard let url = URL(string: "\(tbsHost)/v1/backup/encrypt-key") else {
      throw URLError(.badURL)
    }

    let payload = Auth0StoreEncryptionKeyRequest(encryptionKey: key)
    let request = PortalAPIRequest(url: url, method: .put, payload: payload, bearerToken: bearerToken)
    applyExternalAuthHeaders(request, auth0Token: auth0Token)

    try await requests.execute(request: request, mappingInResponse: Data.self)

    return true
  }
}
