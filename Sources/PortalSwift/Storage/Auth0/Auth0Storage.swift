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
/// ## Usage
/// ```swift
/// let portal = try Portal(clientApiKey, withRpcConfig: rpcConfig)
///
/// portal.registerBackupMethod(.Auth0, withStorage: Auth0Storage(
///   getToken: {
///     // Return a fresh Auth0 ID token (e.g. via Auth0.swift)
///     return try await Auth0.webAuth().credentials().idToken
///   }
/// ))
/// ```
public class Auth0Storage: Storage, PortalStorage {
  public weak var api: PortalApiProtocol?
  public let encryption: PortalEncryptionProtocol

  /// The client API key used for the Authorization header.
  var apiKey: String?

  /// The TBS host URL for external backup endpoints.
  let tbsHost: String

  /// The backup-method discriminator sent to TBS so it selects the Auth0 provider config.
  private let backupMethod = "auth0"

  /// Customer-provided callback that returns a fresh Auth0 ID token.
  private let getToken: () async throws -> String?

  /// HTTP request executor.
  private let requests: PortalRequestsProtocol

  /// Creates a new Auth0Storage instance.
  ///
  /// - Parameters:
  ///   - getToken: A callback that returns a fresh Auth0 ID token.
  ///     **Important:** This callback should return a freshly issued token so that
  ///     retry-on-401 works correctly when a previous token has expired.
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
  /// Sends `Authorization: Bearer {client_api_key}`, `X-External-Token: {auth0_id_token}`,
  /// and `X-Backup-Method: auth0` headers. On 401 response, retries once with a fresh token.
  ///
  /// - Returns: The encryption key string.
  public func read() async throws -> String {
    guard let apiKey = self.apiKey else {
      throw Auth0StorageError.noApiKey
    }

    let auth0Token = try await obtainAuth0Token()

    do {
      return try await fetchEncryptionKey(apiKey: apiKey, auth0Token: auth0Token)
    } catch PortalRequestsError.unauthorized {
      // Token may have expired; retry once with a fresh token
      let refreshedToken = try await obtainAuth0Token()
      return try await fetchEncryptionKey(apiKey: apiKey, auth0Token: refreshedToken)
    } catch {
      throw Auth0StorageError.requestFailed(underlying: error)
    }
  }

  public func validateOperations() async throws -> Bool {
    guard apiKey != nil else {
      throw Auth0StorageError.noApiKey
    }
    let _ = try await obtainAuth0Token()
    return true
  }

  /// Writes the encryption key to TBS via PUT /v1/backup/encrypt-key.
  ///
  /// Sends `Authorization: Bearer {client_api_key}`, `X-External-Token: {auth0_id_token}`,
  /// and `X-Backup-Method: auth0` headers. On 401 response, retries once with a fresh token.
  ///
  /// - Parameter value: The encryption key to store.
  /// - Returns: `true` if the write succeeded.
  public func write(_ value: String) async throws -> Bool {
    guard let apiKey = self.apiKey else {
      throw Auth0StorageError.noApiKey
    }

    let auth0Token = try await obtainAuth0Token()

    do {
      return try await storeEncryptionKey(value, apiKey: apiKey, auth0Token: auth0Token)
    } catch PortalRequestsError.unauthorized {
      // Token may have expired; retry once with a fresh token
      let refreshedToken = try await obtainAuth0Token()
      return try await storeEncryptionKey(value, apiKey: apiKey, auth0Token: refreshedToken)
    } catch {
      throw Auth0StorageError.requestFailed(underlying: error)
    }
  }

  // MARK: - Private Helpers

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
  private func fetchEncryptionKey(apiKey: String, auth0Token: String) async throws -> String {
    guard let url = URL(string: "\(tbsHost)/v1/backup/encrypt-key") else {
      throw URLError(.badURL)
    }

    let request = PortalAPIRequest(url: url, method: .get, bearerToken: apiKey)
    applyExternalAuthHeaders(request, auth0Token: auth0Token)

    let response = try await requests.execute(
      request: request,
      mappingInResponse: Auth0EncryptionKeyResponse.self
    )

    return response.encryptionKey
  }

  /// Stores the encryption key to TBS.
  private func storeEncryptionKey(_ key: String, apiKey: String, auth0Token: String) async throws -> Bool {
    guard let url = URL(string: "\(tbsHost)/v1/backup/encrypt-key") else {
      throw URLError(.badURL)
    }

    let payload = Auth0StoreEncryptionKeyRequest(encryptionKey: key)
    let request = PortalAPIRequest(url: url, method: .put, payload: payload, bearerToken: apiKey)
    applyExternalAuthHeaders(request, auth0Token: auth0Token)

    try await requests.execute(request: request, mappingInResponse: Data.self)

    return true
  }
}
