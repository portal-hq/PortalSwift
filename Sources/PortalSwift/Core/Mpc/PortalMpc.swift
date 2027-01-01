//
//  PortalMpc.swift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import AuthenticationServices
import Foundation
import Security

public protocol PortalMpcProtocol {
  func backup(_ method: BackupMethods, usingProgressCallback: ((MpcStatus) -> Void)?) async throws -> PortalMpcBackupResponse
  func eject(_ method: BackupMethods, withCipherText: String?, andOrganizationBackupShare: String?, andOrganizationSolanaBackupShare: String?) async throws -> [PortalNamespace: String]
  func generate(withProgressCallback: ((MpcStatus) -> Void)?) async throws -> [PortalNamespace: String?]
  func recover(_ method: BackupMethods, withCipherText: String?, usingProgressCallback: ((MpcStatus) -> Void)?) async throws -> [PortalNamespace: String?]
  func generateSolanaWallet(usingProgressCallback: ((MpcStatus) -> Void)?) async throws -> String
  func generateSolanaWalletAndBackupShares(backupMethod: BackupMethods, usingProgressCallback: ((MpcStatus) -> Void)?) async throws -> (solanaAddress: String, backupResponse: PortalMpcBackupResponse)
  func registerBackupMethod(_ method: BackupMethods, withStorage: PortalStorage)
  func setGDriveConfiguration(clientId: String, backupOption: GDriveBackupOption) throws
  func setGDriveView(_ view: UIViewController) throws
  func gDriveSignOut() throws
  @available(iOS 16, *)
  func setPasskeyAuthenticationAnchor(_ anchor: ASPresentationAnchor) throws
  @available(iOS 16, *)
  func setPasskeyConfiguration(relyingParty: String, webAuthnHost: String) throws
  func setPassword(_ value: String) throws
  /// Sets the user the Passkey PRF passkey is created for. See `PasskeyPrfStorage.user`.
  func setPasskeyPrfUser(_ user: PasskeyPrfUser?) throws

  // Deprecated functions
  @available(*, deprecated, renamed: "backup", message: "Please use the async/await implementation of backup().")
  func backup(method: BackupMethods.RawValue, backupConfigs: BackupConfigs?, completion: @escaping (Result<String>) -> Void, progress: ((MpcStatus) -> Void)?)
  @available(*, deprecated, renamed: "backup", message: "Please use the async/await implementation of generate().")
  func generate(completion: @escaping (Result<String>) -> Void, progress: ((MpcStatus) -> Void)?)
  @available(*, deprecated, renamed: "ejectPrivateKey", message: "Please use eject() instead.")
  func ejectPrivateKey(clientBackupCiphertext: String, method: BackupMethods.RawValue, backupConfigs: BackupConfigs?, orgBackupShare: String, completion: @escaping (Result<String>) -> Void)
  @available(*, deprecated, renamed: "recover", message: "Please use the async/await implementation of recover().")
  func recover(cipherText: String, method: BackupMethods.RawValue, backupConfigs: BackupConfigs?, completion: @escaping (Result<String>) -> Void, progress: ((MpcStatus) -> Void)?)
}

public extension PortalMpcProtocol {
  /// Default for conformers written before Passkey PRF: they have no `PasskeyPrfStorage` to set.
  func setPasskeyPrfUser(_: PasskeyPrfUser?) throws {
    throw MpcError.backupMethodNotRegistered("Could not find an instance of `PasskeyPrfStorage`. Please use `portal.registerBackupMethod()`")
  }
}

/// The main interface with Portal's MPC service.
public class PortalMpc: PortalMpcProtocol {
  private var address: String? {
    do {
      return try self.keychain?.getAddress()
    } catch {
      return nil
    }
  }

  private var signingShare: String? {
    do {
      return try self.keychain?.getSigningShare()
    } catch {
      return nil
    }
  }

  private weak var api: PortalApiProtocol?
  private let apiHost: String
  /// The credential presented to the MPC binary. Resolved once above each per-curve fan-out
  /// (generate, backup, recover, Solana generate) so both curves of one operation carry the same
  /// token, and never at construction or registration, so a session rotated or invalidated under
  /// a long-lived `PortalMpc` is seen by the next operation.
  let credentials: PortalCredentials
  private var backupOptions: [BackupMethods: PortalStorage] = [:]
  private let decoder = JSONDecoder()
  private let encoder = JSONEncoder()
  private let featureFlags: FeatureFlags?
  private let host: String
  private let isSimulator: Bool
  private weak var keychain: PortalKeychainProtocol?
  private let logger = PortalLogger.shared
  private let mobile: Mobile
  private let version: String

  private let rsaHeader = "-----BEGIN RSA KEY-----\n"
  private let rsaFooter = "\n-----END RSA KEY-----"
  private let walletModificationOperationGuard = WalletModificationOperationGuard()
  /// Delays, in nanoseconds, before reading the client again when a backup's completion request
  /// succeeded but the client does not list its pairs as active yet.
  var backupCompletionReadBackDelays: [UInt64] = [500_000_000, 1_000_000_000, 2_000_000_000, 4_000_000_000]
  private var isMock: Bool = false

  /// Thread-safe guard to prevent concurrent wallet modifications.
  /// Uses actor isolation to ensure atomic check-and-set operations.
  private actor WalletModificationOperationGuard {
    private var inProgress = false
    private var currentOperation: String?

    func acquire(for operation: String) throws {
      guard !inProgress else {
        throw MpcError.walletModificationAlreadyInProgress
      }
      inProgress = true
      currentOperation = operation
    }

    func release() {
      inProgress = false
      currentOperation = nil
    }
  }

  private var mpcMetadata: MpcMetadata

  /// Create an instance of Portal's MPC service authenticated by `credentials` (a Client API
  /// Key wrapped in `StaticCredentials`, or a session). The token is resolved per operation.
  public init(
    credentials: PortalCredentials,
    api: PortalApiProtocol,
    keychain: PortalKeychainProtocol,
    host: String = "mpc.portalhq.io",
    isSimulator: Bool = false,
    version: String = "v6",
    mobile: Mobile,
    apiHost: String = "api.portalhq.io",
    featureFlags: FeatureFlags? = nil
  ) {
    // Basic setup
    self.api = api
    self.credentials = credentials
    self.host = host
    self.keychain = keychain
    self.version = version
    self.mobile = mobile
    self.apiHost = apiHost.starts(with: "localhost") ? "http://\(apiHost)" : "https://\(apiHost)"

    // Other stuff
    self.featureFlags = featureFlags
    self.isSimulator = isSimulator
    self.mpcMetadata = MpcMetadata(
      clientPlatform: "NATIVE_IOS",
      clientPlatformVersion: SDK_VERSION,
      isMultiBackupEnabled: featureFlags?.isMultiBackupEnabled,
      mpcServerVersion: self.version
    )
  }

  /// Create an instance of Portal's MPC service from a Client API Key.
  ///
  /// Wraps the key in a `StaticCredentials`. Kept non-throwing like the original, so a blank key
  /// surfaces as `PortalCredentialError.unavailable` at the first MPC operation rather than here.
  @available(*, deprecated, message: "Use init(credentials:api:keychain:host:isSimulator:version:mobile:apiHost:featureFlags:) and pass StaticCredentials(apiKey) or a PortalSession.")
  public convenience init(
    apiKey: String,
    api: PortalApiProtocol,
    keychain: PortalKeychainProtocol,
    host: String = "mpc.portalhq.io",
    isSimulator: Bool = false,
    version: String = "v6",
    mobile: Mobile,
    apiHost: String = "api.portalhq.io",
    featureFlags: FeatureFlags? = nil
  ) {
    self.init(
      credentials: StaticCredentials(apiKey),
      api: api,
      keychain: keychain,
      host: host,
      isSimulator: isSimulator,
      version: version,
      mobile: mobile,
      apiHost: apiHost,
      featureFlags: featureFlags
    )
  }

  /*******************************************
   * Public functions
   *******************************************/

  /// Creates a backup share, encrypts it, and stores the private key in cloud storage.
  /// - Parameters:
  ///   - method: Either gdrive or icloud.
  ///   - completion: The callback which includes the cipherText of the backed up share.
  public func backup(
    _ method: BackupMethods,
    usingProgressCallback: ((MpcStatus) -> Void)? = nil
  ) async throws -> PortalMpcBackupResponse {
    if self.version != "v6" {
      throw MpcError.backupNoLongerSupported("[PortalMpc] Backup is no longer supported for this version of MPC. Please use `version = \"v6\"`.")
    }

    try await walletModificationOperationGuard.acquire(for: "backup")

    // A single trace ID is shared across MPC reqId and follow-up API calls for this operation.
    let traceId = generateTraceId()

    do {
      // Read the client fresh: the active backup it lists is the one this backup replaces, and
      // that backup must stay recoverable until this one completes.
      let client = try await self.fetchVerifiedClient(traceId: traceId)
      let replacedBackupSharePairIds = BackupSharePairs.activeBackupSharePairIds(in: client, for: method)
      let isCipherTextStoredByPortal = client.environment?.backupWithPortalEnabled ?? false

      // Obtain the signing share.
      let shares = try await keychain?.getShares() ?? [:]
      usingProgressCallback?(MpcStatus(status: .readingShare, done: false))

      // Derive the storage and throw an error if none was provided.
      guard let storage = self.backupOptions[method] else {
        throw MpcError.unsupportedStorageMethod
      }
      guard try await storage.validateOperations() else {
        throw MpcError.unexpectedErrorOnBackup("Could not validate operations.")
      }

      // Resolved once, above the fan-out, so both curves present the same token and a broken
      // credential fails here as a PortalCredentialError before any binary round trip.
      let token = try PortalCredentialSupport.resolveToken(self.credentials)

      // A derived secret (Passkey PRF) is resolved before the MPC backup runs: that step
      // replaces the share pair on the server, so a passkey prompt cancelled afterwards would
      // leave the previous backup with nothing to decrypt.
      let derivedSecret = try await self.resolveDerivedSecret(method, storage: storage, traceId: traceId)

      // Reported once the passkey prompt, if any, has been answered, so the app does not show
      // share generation while the prompt is still up.
      usingProgressCallback?(MpcStatus(status: MpcStatuses.generatingShare, done: false))

      // Generate both backup shares in parallel
      let generateResponse = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<PortalMpcGenerateResponse, Error>) in
        Task {
          var generateResponse: PortalMpcGenerateResponse = [:]

          // Run both backups in parallel
          if let ed25519SigningShare = shares[PortalCurve.ED25519.rawValue] {
            do {
              async let mpcShare = try getBackupShare(.ED25519, withMethod: method, andSigningShare: ed25519SigningShare.share, reqId: traceId, token: token)

              usingProgressCallback?(MpcStatus(status: .parsingShare, done: false))
              let shareData = try await encoder.encode(mpcShare)
              guard let shareString = String(data: shareData, encoding: .utf8) else {
                throw MpcError.unexpectedErrorOnBackup("Unable to stringify ED25519 share.")
              }

              generateResponse["ED25519"] = try await PortalMpcGeneratedShare(
                id: Self.requiredBackupSharePairId(mpcShare, curve: .ED25519),
                share: shareString
              )
            } catch {
              continuation.resume(throwing: error)
              return
            }
          }
          if let secp256k1SigningShare = shares[PortalCurve.SECP256K1.rawValue]?.share {
            do {
              async let mpcShare = try getBackupShare(.SECP256K1, withMethod: method, andSigningShare: secp256k1SigningShare, reqId: traceId, token: token)

              usingProgressCallback?(MpcStatus(status: .parsingShare, done: false))
              let shareData = try await encoder.encode(mpcShare)
              guard let shareString = String(data: shareData, encoding: .utf8) else {
                throw MpcError.unexpectedErrorOnBackup("Unable to stringify SECP256K1 share.")
              }

              generateResponse["SECP256K1"] = try await PortalMpcGeneratedShare(
                id: Self.requiredBackupSharePairId(mpcShare, curve: .SECP256K1),
                share: shareString
              )
            } catch {
              continuation.resume(throwing: error)
              return
            }
          }

          continuation.resume(returning: generateResponse)
        }
      }

      guard !generateResponse.isEmpty else {
        throw MpcError.unexpectedErrorOnBackup("No signing share to back up.")
      }

      let responseData = try encoder.encode(generateResponse)
      guard let responseString = String(data: responseData, encoding: .utf8) else {
        throw MpcError.unexpectedErrorOnBackup("Unable to stringify into GenerateResponse")
      }

      usingProgressCallback?(MpcStatus(status: .encryptingShare, done: false))
      let encryptResult: EncryptData
      if let derivedSecret, let derivedStorage = storage as? PortalDerivedSecretStorage {
        // The derived secret is used exactly like a backup password, so the cipher text is the
        // same format the Password method and the other SDKs produce.
        let cipherText = try await derivedStorage.encrypt(responseString, withSecret: derivedSecret)
        encryptResult = EncryptData(key: "", cipherText: cipherText)
      } else {
        encryptResult = try await storage.encrypt(responseString)
      }

      // The backup share pairs this backup created, one per curve, in a stable order.
      let shareIds = generateResponse.keys.sorted().compactMap { generateResponse[$0]?.id }

      // The key is stored next to the active backup's key, labelled with this backup's pairs.
      usingProgressCallback?(MpcStatus(status: .storingShare, done: false))
      // A derived secret is recomputed on demand, so there is no key to store.
      if derivedSecret == nil {
        let success = try await storage.write(encryptResult.key, backupSharePairIds: shareIds)
        if !success {
          throw MpcError.unexpectedErrorOnBackup("Unable to write encryption key.")
        }
      }

      // Update the share statuses
      try await self.api?.updateShareStatus(.backup, status: .STORED_CLIENT_BACKUP_SHARE_KEY, sharePairIds: shareIds, traceId: traceId)

      // With Portal-Managed Backups, how this backup's completion was confirmed; nil otherwise.
      var portalManagedCompletion: BackupCompletion?
      if isCipherTextStoredByPortal {
        // Storing the cipher text completes each pair, and Portal makes this backup the active
        // one once every pair is completed.
        let completion = try await storeCipherTextWithPortal(
          method,
          backupSharePairIds: shareIds,
          cipherText: encryptResult.cipherText,
          traceId: traceId
        )
        portalManagedCompletion = completion
        if completion == .completed {
          await finishCompletedBackup(
            storage,
            backupSharePairIds: shareIds,
            replacedBackupSharePairIds: replacedBackupSharePairIds,
            traceId: traceId
          )
        }
      }

      // Best effort: a failure here must not hide a backup Portal may already list as active, or
      // the cipher text a self-managed app still has to store.
      await refreshClientMetadata(traceId: traceId, context: "backup")

      await walletModificationOperationGuard.release()

      // Send the last progress update
      usingProgressCallback?(MpcStatus(status: .done, done: true))

      // Return the Backup response
      return PortalMpcBackupResponse(
        cipherText: encryptResult.cipherText,
        shareIds: shareIds,
        traceId: traceId,
        completeBackup: { [self, portalManagedCompletion] in
          try await self.completeBackup(
            method,
            storage: storage,
            backupSharePairIds: shareIds,
            replacedBackupSharePairIds: replacedBackupSharePairIds,
            portalManagedCompletion: portalManagedCompletion,
            traceId: traceId
          )
        }
      )
    } catch {
      await walletModificationOperationGuard.release()
      throw error
    }
  }

  // MARK: - Backup completion

  /// Completes exactly this backup's pairs, then confirms Portal lists them as the active backup.
  ///
  /// It never completes pairs by backup method, which could complete another backup. Safe to
  /// call again: completed pairs stay as they are, and pairs a newer backup replaced fail with
  /// the API's 404 without deleting anything.
  ///
  /// With Portal-Managed Backups (`portalManagedCompletion` is set), `backup` already stored the
  /// cipher text, which completed the pairs, and confirmed the backup, so this returns right
  /// away and never throws: it must not report a backup that succeeded as failed. When `backup`
  /// could not read the client back, the clean-up it skipped is tried once more.
  private func completeBackup(
    _ method: BackupMethods,
    storage: PortalStorage,
    backupSharePairIds: [String],
    replacedBackupSharePairIds: [String],
    portalManagedCompletion: BackupCompletion?,
    traceId: String
  ) async throws {
    if let portalManagedCompletion {
      if portalManagedCompletion != .completed {
        await retryPortalManagedBackupFinish(
          method,
          storage: storage,
          backupSharePairIds: backupSharePairIds,
          replacedBackupSharePairIds: replacedBackupSharePairIds,
          traceId: traceId
        )
      }
      return
    }

    // `api` is held weakly. Without it nothing can be completed, which must not read as success.
    guard self.api != nil else {
      throw MpcError.clientInformationUnavailable
    }

    try await walletModificationOperationGuard.acquire(for: "completeBackup")

    do {
      let completion = try await completeBackupSharePairs(method, backupSharePairIds: backupSharePairIds, traceId: traceId)

      if completion == .completed {
        await finishCompletedBackup(
          storage,
          backupSharePairIds: backupSharePairIds,
          replacedBackupSharePairIds: replacedBackupSharePairIds,
          traceId: traceId
        )
      }

      // Best effort: the backup is complete, or its completion stands unconfirmed.
      await refreshClientMetadata(traceId: traceId, context: "completeBackup")

      await walletModificationOperationGuard.release()
    } catch {
      await walletModificationOperationGuard.release()
      throw error
    }
  }

  /// Best effort, for a Portal-managed backup whose completion `backup` could not read back: if
  /// Portal now lists it as the active backup, finishes it as `backup` would have. Skipped while
  /// another wallet operation runs, since that one may be replacing the backup. Never throws.
  private func retryPortalManagedBackupFinish(
    _ method: BackupMethods,
    storage: PortalStorage,
    backupSharePairIds: [String],
    replacedBackupSharePairIds: [String],
    traceId: String
  ) async {
    do {
      try await walletModificationOperationGuard.acquire(for: "completeBackup")
    } catch {
      self.logger.info("[PortalMpc] completeBackup: another wallet operation is running, so the backup's clean-up is left to the next backup.")
      return
    }

    if await readBackupCompletion(method, backupSharePairIds: backupSharePairIds, traceId: traceId) == .completed {
      await finishCompletedBackup(
        storage,
        backupSharePairIds: backupSharePairIds,
        replacedBackupSharePairIds: replacedBackupSharePairIds,
        traceId: traceId
      )
    }

    await walletModificationOperationGuard.release()
  }

  /// Stores the cipher text of every pair, which completes each of them. A failed request may
  /// still have been committed, so its outcome is read back before failing.
  private func storeCipherTextWithPortal(
    _ method: BackupMethods,
    backupSharePairIds: [String],
    cipherText: String,
    traceId: String
  ) async throws -> BackupCompletion {
    guard let api = self.api else {
      throw MpcError.clientInformationUnavailable
    }

    for backupSharePairId in backupSharePairIds {
      do {
        let successful = try await api.storeClientCipherText(backupSharePairId, cipherText: cipherText, traceId: traceId)
        if !successful {
          self.logger.error("[PortalMpc] Unable to store client cipherText.")
          throw MpcError.unableToStoreClientCipherText
        }
      } catch {
        let storedCipherText = try? await api.getClientCipherText(backupSharePairId, traceId: traceId)
        guard storedCipherText == cipherText else {
          throw error
        }
      }
    }

    return try await confirmBackupCompleted(method, backupSharePairIds: backupSharePairIds, traceId: traceId)
  }

  /// Marks exactly these pairs as stored. A failed request may still have been committed, so
  /// the client is read back before failing.
  private func completeBackupSharePairs(
    _ method: BackupMethods,
    backupSharePairIds: [String],
    traceId: String
  ) async throws -> BackupCompletion {
    guard let api = self.api else {
      throw MpcError.clientInformationUnavailable
    }

    do {
      try await api.updateShareStatus(.backup, status: .STORED_CLIENT_BACKUP_SHARE, sharePairIds: backupSharePairIds, traceId: traceId)
    } catch {
      if await readBackupCompletion(method, backupSharePairIds: backupSharePairIds, traceId: traceId) == .completed {
        return .completed
      }
      throw error
    }

    return try await confirmBackupCompleted(method, backupSharePairIds: backupSharePairIds, traceId: traceId)
  }

  /// Called once the request that completes the pairs has succeeded. Throws only when Portal
  /// lists other pairs as the active backup. When the client cannot be read, the completion
  /// stands but is unconfirmed: it returns `.unknown`, and the replaced backup's keys are kept.
  private func confirmBackupCompleted(
    _ method: BackupMethods,
    backupSharePairIds: [String],
    traceId: String
  ) async throws -> BackupCompletion {
    var completion = await readBackupCompletion(method, backupSharePairIds: backupSharePairIds, traceId: traceId)
    // A cancelled read reads as `.unknown`, which would resolve as success: report the
    // cancellation instead.
    try Task.checkCancellation()
    // The request that completed the pairs succeeded, so a client read that does not list them
    // yet may be stale (Portal can serve reads from a replica): read again before failing.
    for delay in self.backupCompletionReadBackDelays where completion == .incomplete {
      try await Task.sleep(nanoseconds: delay)
      completion = await readBackupCompletion(method, backupSharePairIds: backupSharePairIds, traceId: traceId)
      try Task.checkCancellation()
    }
    if completion == .incomplete {
      throw MpcError.backupCompletionNotConfirmed(backupSharePairIds.joined(separator: ", "))
    }
    return completion
  }

  private func readBackupCompletion(
    _ method: BackupMethods,
    backupSharePairIds: [String],
    traceId: String
  ) async -> BackupCompletion {
    guard let api = self.api else {
      return .unknown
    }

    do {
      let client = try await api.getClient(traceId: traceId)
      return BackupSharePairs.completion(of: backupSharePairIds, for: method, in: client)
    } catch {
      self.logger.warn("[PortalMpc] Unable to read the backup completion: \(error)")
      return .unknown
    }
  }

  /// Only call it once Portal lists `backupSharePairIds` as the active backup. Copies the new key
  /// to the unlabelled key older SDK versions read, then deletes the replaced backup's keys once
  /// Portal reports its pairs as deleted. Failures are logged: a key that is kept only takes up
  /// storage.
  private func finishCompletedBackup(
    _ storage: PortalStorage,
    backupSharePairIds: [String],
    replacedBackupSharePairIds: [String],
    traceId: String
  ) async {
    do {
      try await storage.promoteBackupKey(backupSharePairIds: backupSharePairIds)
    } catch {
      self.logger.warn("[PortalMpc] Unable to promote the backup key: \(error)")
    }

    var deletedBackupSharePairIds: [String] = []
    for backupSharePairId in replacedBackupSharePairIds where !backupSharePairIds.contains(backupSharePairId) {
      if await isBackupSharePairDeleted(backupSharePairId, traceId: traceId) {
        deletedBackupSharePairIds.append(backupSharePairId)
      }
    }
    guard !deletedBackupSharePairIds.isEmpty else {
      return
    }

    do {
      try await storage.deleteBackupKeys(backupSharePairIds: deletedBackupSharePairIds)
    } catch {
      self.logger.warn("[PortalMpc] Unable to delete the replaced backup keys: \(error)")
    }
  }

  /// The cipher text read returns 404 only when no backup share pair with that id exists for the
  /// client; pair ids are never reused. A pending or legacy pair answers without a cipher text,
  /// which is not a deletion.
  private func isBackupSharePairDeleted(_ backupSharePairId: String, traceId: String) async -> Bool {
    do {
      _ = try await api?.getClientCipherText(backupSharePairId, traceId: traceId)
      return false
    } catch let error as PortalRequestsError {
      return error.httpStatusCode == 404
    } catch {
      return false
    }
  }

  private enum BackupSharesPurpose {
    /// Recovery restores every curve, so every curve's pair must be completed.
    case recover
    /// An eject uses only `curves`, so only their pairs are checked.
    case eject(curves: Set<PortalCurve>)
  }

  /// Decrypts the backup with the stored key, trying every key the storage holds when it can
  /// list them, the active backup's first. Only a wrong-key failure moves on to the next key; any
  /// other failure means the cipher text or the storage is unusable. The decrypted backup must
  /// then belong to completed pairs, except for Password backups, whose key is the user's
  /// password, and self-managed ejects, which run on the cipher text and organization share the
  /// app supplies.
  ///
  /// Password and Passkey PRF backups have a single key, the user's password or the passkey's
  /// derived secret, read once; the other methods' keys are tried one by one.
  private func decryptBackupShares(
    _ cipherText: String,
    method: BackupMethods,
    storage: PortalStorage,
    client: ClientResponse,
    purpose: BackupSharesPurpose,
    traceId: String,
    onDecrypting: (() -> Void)? = nil
  ) async throws -> String {
    let plaintext: String
    if let resolvedSingleKey = try await self.readSingleKey(from: storage, method: method, traceId: traceId) {
      onDecrypting?()
      let decrypted = try await storage.decrypt(cipherText, withKey: resolvedSingleKey)
      if method == .Password {
        return decrypted
      }
      plaintext = decrypted
    } else {
      plaintext = try await self.decryptWithStoredKeys(cipherText, method: method, storage: storage, client: client, onDecrypting: onDecrypting)
    }

    let curves: Set<PortalCurve>?
    switch purpose {
    case .recover:
      curves = nil
    case let .eject(ejectedCurves):
      guard client.environment?.backupWithPortalEnabled ?? false else {
        return plaintext
      }
      curves = ejectedCurves
    }

    try await assertActiveBackupSharePairs(plaintext, client: client, curves: curves, traceId: traceId)
    return plaintext
  }

  /// Tries every key the storage holds, the active backup's first, moving on only after a
  /// wrong-key failure.
  private func decryptWithStoredKeys(
    _ cipherText: String,
    method: BackupMethods,
    storage: PortalStorage,
    client: ClientResponse,
    onDecrypting: (() -> Void)?
  ) async throws -> String {
    var plaintext: String?
    var lastDecryptFailure: Error?
    var hasStartedDecrypting = false

    let key = try await storage.readFirstMatchingKey(
      backupSharePairIds: BackupSharePairs.activeBackupSharePairIds(in: client, for: method)
    ) { candidate in
      if !hasStartedDecrypting {
        hasStartedDecrypting = true
        onDecrypting?()
      }

      do {
        plaintext = try await storage.decrypt(cipherText, withKey: candidate)
        return true
      } catch where BackupSharePairs.isDecryptFailure(error) {
        lastDecryptFailure = error
        return false
      }
    }

    guard key != nil, let plaintext else {
      throw lastDecryptFailure ?? MpcError.failedToGetBackupFromStorage
    }
    return plaintext
  }

  /// Checks the decrypted backup belongs to completed pairs. A client read right after a backup
  /// completed can still list the previous pairs, so the client is read again before failing.
  private func assertActiveBackupSharePairs(
    _ plaintext: String,
    client: ClientResponse,
    curves: Set<PortalCurve>?,
    traceId: String
  ) async throws {
    do {
      try BackupSharePairs.assertActiveBackupSharePair(plaintext, in: client, curves: curves)
    } catch let error as MpcError {
      guard case .backupSharePairNotActive = error else {
        throw error
      }

      var lastError: Error = error
      for delay in self.backupCompletionReadBackDelays {
        try await Task.sleep(nanoseconds: delay)
        guard let freshClient = try? await self.api?.getClient(traceId: traceId) else {
          // A cancelled read must not end as `backupSharePairNotActive`.
          try Task.checkCancellation()
          continue
        }
        do {
          try BackupSharePairs.assertActiveBackupSharePair(plaintext, in: freshClient, curves: curves)
          return
        } catch {
          lastError = error
        }
      }
      throw lastError
    }
  }

  /// Refreshes the cached client and the keychain metadata, logging a failure instead of throwing.
  private func refreshClientMetadata(traceId: String, context: String) async {
    do {
      try await self.api?.refreshClient(traceId: traceId)
      try await self.keychain?.loadMetadata()
    } catch {
      self.logger.warn("[PortalMpc] \(context): unable to refresh the client metadata: \(error)")
    }
  }

  /// Reads the client fresh from Portal, not from the cache, and requires at least one wallet.
  private func fetchVerifiedClient(traceId: String) async throws -> ClientResponse {
    guard let api = self.api else {
      throw MpcError.clientInformationUnavailable
    }

    let client = try await api.getClient(traceId: traceId)
    guard !client.wallets.isEmpty else {
      throw MpcError.clientInformationUnavailable
    }

    return client
  }

  private static func requiredBackupSharePairId(_ share: MpcShare, curve: PortalCurve) throws -> String {
    guard let backupSharePairId = share.backupSharePairId, !backupSharePairId.isEmpty else {
      throw MpcError.unableToDeriveBackupSharePairId(curve.rawValue)
    }
    return backupSharePairId
  }

  public func eject(
    _ method: BackupMethods,
    withCipherText: String? = nil,
    andOrganizationBackupShare: String? = nil,
    andOrganizationSolanaBackupShare: String? = nil
  ) async throws -> [PortalNamespace: String] {
    if self.version != "v6" {
      throw MpcError.backupNoLongerSupported("[PortalMpc] Eject is no longer supported for this version of MPC. Please use `version = \"v6\"`.")
    }

    // Eject reads the backup that a new backup may replace, and ends MPC for the wallet on Portal,
    // so it never runs alongside a generate, backup, or recovery.
    try await walletModificationOperationGuard.acquire(for: "eject")

    do {
      let privateKeys = try await self.ejectWithLock(
        method,
        withCipherText: withCipherText,
        andOrganizationBackupShare: andOrganizationBackupShare,
        andOrganizationSolanaBackupShare: andOrganizationSolanaBackupShare
      )
      await walletModificationOperationGuard.release()
      return privateKeys
    } catch {
      await walletModificationOperationGuard.release()
      throw error
    }
  }

  private func ejectWithLock(
    _ method: BackupMethods,
    withCipherText: String?,
    andOrganizationBackupShare: String?,
    andOrganizationSolanaBackupShare: String?
  ) async throws -> [PortalNamespace: String] {
    // A single trace ID is shared across follow-up API calls for this operation.
    let traceId = generateTraceId()

    var cipherText = withCipherText
    var organizationShare = andOrganizationBackupShare

    guard let storage = self.backupOptions[method] else {
      throw MpcError.unexpectedErrorOnEject("Backup method \(method.rawValue) not registered.")
    }

    let client = try await self.fetchVerifiedClient(traceId: traceId)

    let activeBackupSharePairs = BackupSharePairs.activeBackupSharePairs(in: client, for: method)
    let Ed25519WalletId = activeBackupSharePairs.first { $0.curve == .ED25519 }?.walletId

    // Always enforce Ethereum values are present
    guard let secp256k1BackupSharePair = activeBackupSharePairs.first(where: { $0.curve == .SECP256K1 }) else {
      throw MpcError.unableToEjectWallet("No backed up wallet found for curve SECP256K1.")
    }
    let SECP256K1WalletId = secp256k1BackupSharePair.walletId
    let backupSharePairId = secp256k1BackupSharePair.id

    var organizationShareEd25519 = andOrganizationSolanaBackupShare

    // A passkey storage with no presentation anchor can't show its prompt. Check before
    // `prepareEject`, which uses up the wallet's one-time eject permission.
    if #available(iOS 16, *), let passkeyStorage = storage as? PasskeyStorage {
      guard try await passkeyStorage.validateOperations() else {
        throw MpcError.unexpectedErrorOnEject("Could not validate operations.")
      }
    }
    if #available(iOS 18.4, *), method == .PasskeyPrf, let prfStorage = storage as? PasskeyPrfStorage {
      try await prfStorage.requirePresentationAnchor()
    }

    let backupWithPortal = client.environment?.backupWithPortalEnabled ?? false
    if backupWithPortal {
      cipherText = try await self.api?.getClientCipherText(backupSharePairId, traceId: traceId)
    }

    // Always enforce Ethereum values are present
    guard let cipherText else {
      throw MpcError.noBackupCipherTextFound
    }
    // An organization share the app passed in is checked here, before the backup prompt, as before.
    if !backupWithPortal, organizationShare == nil {
      throw MpcError.noOrganizationShareFound("No organization share found for Ethereum wallet.")
    }

    // Read and decrypt the backup before asking Portal for the organization share. `prepareEject`
    // uses up the custodian's eject permission when it returns the share, so a read that failed
    // after it (no passkey on this device, a dismissed prompt, a wrong password, a Drive error)
    // would leave the user unable to retry with another backup method until the custodian enabled
    // eject again.
    //
    // The same goes for a backup that isn't the active one, so its pairs are checked here too.
    // Whether Portal returns an ED25519 organization share isn't known yet, so that pair is
    // checked whenever there is one to ask for.
    let mayEjectEd25519 = Ed25519WalletId != nil || organizationShareEd25519 != nil
    let decryptedString = try await self.decryptBackupShares(
      cipherText,
      method: method,
      storage: storage,
      client: client,
      purpose: .eject(curves: mayEjectEd25519 ? [.SECP256K1, .ED25519] : [.SECP256K1]),
      traceId: traceId
    )

    // Use the new formatShares function
    let formattedShares = try await formatShares(sharesJSONString: decryptedString)

    if backupWithPortal {
      organizationShare = try await self.api?.prepareEject(SECP256K1WalletId, method, traceId: traceId)

      // Conditionally prepare eject for Solana wallets
      if let Ed25519WalletId {
        organizationShareEd25519 = try? await self.api?.prepareEject(Ed25519WalletId, method, traceId: traceId)
      }
    }

    guard let organizationShare else {
      throw MpcError.noOrganizationShareFound("No organization share found for Ethereum wallet.")
    }

    var privateKeys: [PortalNamespace: String] = [:]

    if let secp256k1Share = formattedShares["SECP256K1"] {
      let ejectResponse = await self.mobile.MobileEjectWalletAndDiscontinueMPC(secp256k1Share.share, organizationShare)
      guard let jsonData = ejectResponse.data(using: .utf8) else {
        throw JSONParseError.stringToDataConversionFailed
      }

      let ejectResult: EjectResult = try decoder.decode(EjectResult.self, from: jsonData)

      if let error = ejectResult.error, error.isValid() {
        // Classified like every other binary result: an `AUTH_FAILED` here invalidates the
        // session and notifies the host, instead of surfacing as a generic eject error while the
        // dead credential stays live. Eject hands the binary no token, so there is none to match.
        throw self.mpcError(from: error, rejectedToken: nil, context: "PortalMpc.eject")
      }

      privateKeys[.eip155] = ejectResult.privateKey
    }

    if let ed25519Share = formattedShares["ED25519"],
       let organizationShareEd25519
    {
      let ejectResponse = await self.mobile.MobileEjectWalletAndDiscontinueMPCEd25519(ed25519Share.share, organizationShareEd25519)
      guard let jsonData = ejectResponse.data(using: .utf8) else {
        throw JSONParseError.stringToDataConversionFailed
      }

      let ejectResult: EjectResult = try decoder.decode(EjectResult.self, from: jsonData)

      if let error = ejectResult.error, error.isValid() {
        // Classified like every other binary result: an `AUTH_FAILED` here invalidates the
        // session and notifies the host, instead of surfacing as a generic eject error while the
        // dead credential stays live. Eject hands the binary no token, so there is none to match.
        throw self.mpcError(from: error, rejectedToken: nil, context: "PortalMpc.eject")
      }

      privateKeys[.solana] = ejectResult.privateKey
    }

    _ = try await self.api?.eject(traceId: traceId)

    guard privateKeys[.eip155] != nil else {
      throw MpcError.unexpectedErrorOnEject("Unable to find private key for Ethereum wallet.")
    }

    return privateKeys
  }

  public func generate(withProgressCallback: ((MpcStatus) -> Void)? = nil) async throws -> [PortalNamespace: String?] {
    if self.version != "v6" {
      throw MpcError.generateNoLongerSupported("[PortalMpc] Generate is no longer supported for this version of MPC. Please use `version = \"v6\"`.")
    }

    try await walletModificationOperationGuard.acquire(for: "generate")

    // A single trace ID is shared across MPC reqId and follow-up API calls for this operation.
    let traceId = generateTraceId()

    do {
      let generateResponse: PortalMpcGenerateResponse
      if self.featureFlags?.usePreGeneratedWallet == true {
        // Try the pre-generated wallet HTTP path, falling back to the binary DKG flow ONLY on a
        // server-side (5xx) failure, which is transient and safe to retry. Every other failure —
        // 4xx client errors (e.g. the enclave "wallet already exists" precheck), auth failures,
        // network/URL errors, and share decode/validation failures — is surfaced immediately,
        // since a binary retry would not resolve them and would only add a full DKG round of latency.
        do {
          generateResponse = try await self.generateSigningSharesViaApi(withProgressCallback: withProgressCallback, reqId: traceId)
        } catch {
          guard PortalMpc.isRetryableServerError(error) else {
            self.logger.error("[PortalMpc] Pre-generated wallet generation failed with a non-retryable error; not falling back to the binary: \(error.localizedDescription)")
            throw error
          }
          self.logger.error("[PortalMpc] Pre-generated wallet generation failed with a server (5xx) error, falling back to the binary: \(error.localizedDescription)")
          generateResponse = try await self.generateSigningSharesViaBinary(withProgressCallback: withProgressCallback, reqId: traceId)
        }
      } else {
        generateResponse = try await self.generateSigningSharesViaBinary(withProgressCallback: withProgressCallback, reqId: traceId)
      }

      withProgressCallback?(MpcStatus(status: .storingShare, done: false))
      try await self.keychain?.setShares(generateResponse)

      // Update share statuses
      let shareIds: [String] = generateResponse.values.map { share in
        share.id
      }
      try await self.api?.updateShareStatus(.signing, status: .STORED_CLIENT, sharePairIds: shareIds, traceId: traceId)

      // Reset the metadata in the Keychain
      try await self.api?.refreshClient(traceId: traceId)
      try await self.keychain?.loadMetadata()

      let addresses = try await keychain?.getAddresses() ?? [:]

      await walletModificationOperationGuard.release()
      withProgressCallback?(MpcStatus(status: .done, done: true))

      return addresses
    } catch {
      await walletModificationOperationGuard.release()
      throw error
    }
  }

  /// Generates both signing shares using the MPC binary (the default, on-device DKG flow).
  private func generateSigningSharesViaBinary(withProgressCallback: ((MpcStatus) -> Void)? = nil, reqId: String?) async throws -> PortalMpcGenerateResponse {
    // Resolved once, above the fan-out, so both curves present the same token and a broken
    // credential fails here as a PortalCredentialError before any DKG round starts.
    let token = try PortalCredentialSupport.resolveToken(self.credentials)

    // Generate both signing shares in parallel
    return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<PortalMpcGenerateResponse, Error>) in
      Task { [self] in
        do {
          self.logger.info("Generating wallet: generating signing shares using the binary MPC flow.")
          withProgressCallback?(MpcStatus(status: .generatingShare, done: false))

          var generateResponse: PortalMpcGenerateResponse = [:]

          async let ed25519Generate = try self.getSigningShare(.ED25519, reqId: reqId, token: token)
          async let secp256k1Generate = try self.getSigningShare(.SECP256K1, reqId: reqId, token: token)

          let (ed25519MpcShare, secp256k1MpcShare) = try await (ed25519Generate, secp256k1Generate)

          withProgressCallback?(MpcStatus(status: .parsingShare, done: false))

          // Parse ED25519 Share
          let ed25519ShareData = try self.encoder.encode(ed25519MpcShare)
          guard let ed25519ShareString = String(data: ed25519ShareData, encoding: .utf8) else {
            throw MpcError.unexpectedErrorOnGenerate("Unable to stringify ED25519 share.")
          }
          generateResponse["ED25519"] = PortalMpcGeneratedShare(
            id: ed25519MpcShare.signingSharePairId ?? "",
            share: ed25519ShareString
          )

          // Parse SECP256K1 Share
          let secp256k1ShareData = try self.encoder.encode(secp256k1MpcShare)
          guard let secp256k1ShareString = String(data: secp256k1ShareData, encoding: .utf8) else {
            throw MpcError.unexpectedErrorOnGenerate("Unable to stringify SECP256K1 share.")
          }
          generateResponse["SECP256K1"] = PortalMpcGeneratedShare(
            id: secp256k1MpcShare.signingSharePairId ?? "",
            share: secp256k1ShareString
          )

          continuation.resume(returning: generateResponse)
        } catch {
          continuation.resume(throwing: error)
          return
        }
      }
    }
  }

  /// Generates both signing shares via the Enclave MPC API `POST /v1/generate` endpoint, opting
  /// into the pre-generated wallet pool. The API returns both curves in a single call.
  private func generateSigningSharesViaApi(withProgressCallback: ((MpcStatus) -> Void)? = nil, reqId: String?) async throws -> PortalMpcGenerateResponse {
    self.logger.info("Generating wallet: generating signing shares using the API MPC Enclave flow.")
    withProgressCallback?(MpcStatus(status: .generatingShare, done: false))

    guard let api = self.api else {
      throw MpcError.unexpectedErrorOnGenerate("Portal API is unavailable for pre-generated wallet generation.")
    }

    // Send the same metadata we send to the binary. The per-curve `curve` is irrelevant here
    // because the API generates both curves in a single request.
    var metadata = self.mpcMetadata
    metadata.reqId = reqId
    let metadataString = try metadata.jsonString()

    let apiResponse = try await api.generatePreGeneratedShares(metadataStr: metadataString, traceId: reqId)

    withProgressCallback?(MpcStatus(status: .parsingShare, done: false))

    var generateResponse: PortalMpcGenerateResponse = [:]
    generateResponse["ED25519"] = try self.makeGeneratedShare(from: apiResponse.ed25519, forCurve: .ED25519)
    generateResponse["SECP256K1"] = try self.makeGeneratedShare(from: apiResponse.secp256k1, forCurve: .SECP256K1)

    return generateResponse
  }

  /// Transforms an API curve share (base64-encoded `MpcShare`) into the same stored format the
  /// binary path produces (a JSON-stringified `MpcShare`).
  private func makeGeneratedShare(from curveShare: GenerateApiCurveShare, forCurve: PortalCurve) throws -> PortalMpcGeneratedShare {
    guard let shareData = PortalMpc.decodeStandardBase64(curveShare.share) else {
      throw MpcError.unableToDecodeShare
    }

    let mpcShare = try self.decoder.decode(MpcShare.self, from: shareData)

    guard let signingSharePairId = mpcShare.signingSharePairId, !signingSharePairId.isEmpty else {
      throw MpcError.unexpectedErrorOnGenerate("Missing signingSharePairId for \(forCurve.rawValue) pre-generated share.")
    }

    // Re-encode to a JSON string to match exactly what the binary path stores.
    let reEncodedData = try self.encoder.encode(mpcShare)
    guard let shareString = String(data: reEncodedData, encoding: .utf8) else {
      throw MpcError.unexpectedErrorOnGenerate("Unable to stringify \(forCurve.rawValue) share.")
    }

    // Use the decoded `signingSharePairId` (not the response envelope `id`) so the stored
    // share id matches exactly what the binary path produces. Downstream `updateShareStatus`
    // is keyed off this id, so the two paths must stay identical.
    return PortalMpcGeneratedShare(id: signingSharePairId, share: shareString)
  }

  /// Reports whether an error from the pre-generated wallet API is a server-side (5xx) failure —
  /// the only case where we fall back to the on-device binary DKG flow, since a 5xx is transient
  /// and safe to retry. Every other failure (4xx client errors such as "wallet already exists",
  /// auth failures, network/URL errors, and share decode/validation failures) is surfaced
  /// immediately, because a binary retry would not resolve it and would only add DKG latency.
  static func isRetryableServerError(_ error: Error) -> Bool {
    guard let requestError = error as? PortalRequestsError else {
      return false
    }

    switch requestError {
    case .internalServerError:
      return true
    default:
      return false
    }
  }

  /// Decodes a standard-alphabet base64 string into `Data`. The Enclave MPC API returns shares as
  /// base64 `RawStdEncoding` (no `=` padding), while `Data(base64Encoded:)` requires correct
  /// padding, so we re-add it. The standard (not URL-safe) alphabet is used intentionally.
  static func decodeStandardBase64(_ value: String) -> Data? {
    var base64 = value
    let remainder = base64.count % 4
    if remainder > 0 {
      base64.append(String(repeating: "=", count: 4 - remainder))
    }
    return Data(base64Encoded: base64)
  }

  public func recover(
    _ method: BackupMethods,
    withCipherText: String? = nil,
    usingProgressCallback: ((MpcStatus) -> Void)? = nil
  ) async throws -> [PortalNamespace: String?] {
    if self.version != "v6" {
      throw MpcError.backupNoLongerSupported("[PortalMpc] Backup is no longer supported for this version of MPC. Please use `version = \"v6\"`.")
    }

    try await walletModificationOperationGuard.acquire(for: "recover")

    // A single trace ID is shared across MPC reqId and follow-up API calls for this operation.
    let traceId = generateTraceId()

    do {
      // A passkey storage with no presentation anchor can't show its prompt, so stop before any
      // network call, as backup and eject do. `.PasskeyPrf` keeps its own order: a missing
      // enrolled passkey is reported before a missing anchor.
      if #available(iOS 16, *), let passkeyStorage = self.backupOptions[method] as? PasskeyStorage {
        guard try await passkeyStorage.validateOperations() else {
          throw MpcError.unexpectedErrorOnRecover("Could not validate operations.")
        }
      }

      // Read the client fresh: its active backup decides which cipher text and key recover.
      let client = try await self.fetchVerifiedClient(traceId: traceId)

      var cipherText = withCipherText

      // Fetch the cipherText if necessary
      if client.environment?.backupWithPortalEnabled ?? false {
        // Every pair of a backup stores the same cipher text; the SECP256K1 wallet's is read.
        guard let backupSharePair = BackupSharePairs.activeCipherTextBackupSharePair(in: client, for: method) else {
          throw MpcError.noValidBackupFound
        }

        cipherText = try await self.api?.getClientCipherText(backupSharePair.id, traceId: traceId)
      }

      guard let cipherText else {
        throw MpcError.noBackupCipherTextFound
      }

      guard let storage = self.backupOptions[method] else {
        throw MpcError.unexpectedErrorOnRecover("Storage method \(method.rawValue) not registered.")
      }

      // Resolved once, above the fan-out and before the storage read, so a dead session fails
      // here instead of after the user has been prompted for their backup.
      let token = try PortalCredentialSupport.resolveToken(self.credentials)

      // Read and decrypt in the caller's task, not in the unstructured one below: that one does
      // not inherit cancellation, so a cancelled recovery would leave a storage that waits on the
      // user (the Passkey PRF prompt) waiting, keep scanning stored keys (Google Drive), and carry
      // on to recover the shares.
      usingProgressCallback?(MpcStatus(status: .readingShare, done: false))
      let decryptedSharesString = try await self.decryptBackupShares(
        cipherText,
        method: method,
        storage: storage,
        client: client,
        purpose: .recover,
        traceId: traceId,
        onDecrypting: { usingProgressCallback?(MpcStatus(status: .decryptingShare, done: false)) }
      )
      usingProgressCallback?(MpcStatus(status: .parsingShare, done: false))
      let shares = try await formatShares(sharesJSONString: decryptedSharesString)

      // The task below does not see a cancellation, so stop here before any share is recovered.
      try Task.checkCancellation()

      let recoverResponse = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<PortalMpcGenerateResponse, Error>) in
        Task {
          do {
            usingProgressCallback?(MpcStatus(status: .generatingShare, done: false))
            var recoverResponse: PortalMpcGenerateResponse = [:]
            if let shares = try? await keychain?.getShares() {
              recoverResponse = shares
            }

            var recoveredShareCount = 0

            if let ed25519Share = shares[PortalCurve.ED25519.rawValue] {
              //  The share's already been backed up, recover it
              async let ed25519MpcShare = try recoverSigningShare(.ED25519, withMethod: method, andBackupShare: ed25519Share.share, reqId: traceId, token: token)

              let shareData = try await encoder.encode(ed25519MpcShare)
              guard let shareString = String(data: shareData, encoding: .utf8) else {
                throw MpcError.unexpectedErrorOnBackup("Unable to stringify ED25519 share.")
              }

              recoverResponse["ED25519"] = try await PortalMpcGeneratedShare(
                id: ed25519MpcShare.signingSharePairId ?? "",
                share: shareString
              )
              recoveredShareCount += 1
            }

            if let secp256k1Share = shares[PortalCurve.SECP256K1.rawValue] {
              async let secp256k1MpcShare = try recoverSigningShare(.SECP256K1, withMethod: method, andBackupShare: secp256k1Share.share, reqId: traceId, token: token)

              let shareData = try await encoder.encode(secp256k1MpcShare)
              guard let shareString = String(data: shareData, encoding: .utf8) else {
                throw MpcError.unexpectedErrorOnBackup("Unable to stringify SECP256K1 share.")
              }

              recoverResponse["SECP256K1"] = try await PortalMpcGeneratedShare(
                id: secp256k1MpcShare.signingSharePairId ?? "",
                share: shareString
              )
              recoveredShareCount += 1
            }

            // Check if any shares were recovered
            if recoveredShareCount == 0 {
              throw MpcError.unexpectedErrorOnRecover("No valid shares found in the backup data")
            }

            continuation.resume(returning: recoverResponse)
          } catch {
            continuation.resume(throwing: error)
            return
          }
        }
      }

      usingProgressCallback?(MpcStatus(status: .storingShare, done: false))
      try await self.keychain?.setShares(recoverResponse)

      // Update share statuses
      let shareIds: [String] = recoverResponse.values.map { share in
        share.id
      }

      try await self.api?.updateShareStatus(.signing, status: .STORED_CLIENT, sharePairIds: shareIds, traceId: traceId)

      // Reset the metadata in the Keychain
      try await self.api?.refreshClient(traceId: traceId)
      try await self.keychain?.loadMetadata()

      let addresses = try await keychain?.getAddresses() ?? [:]

      await walletModificationOperationGuard.release()
      usingProgressCallback?(MpcStatus(status: .done, done: true))

      return addresses
    } catch {
      await walletModificationOperationGuard.release()
      throw error
    }
  }

  private func generateSolanaWallet(callerFuncName: String, usingProgressCallback: ((MpcStatus) -> Void)? = nil) async throws -> [PortalNamespace: String?] {
    if self.version != "v6" {
      throw MpcError.backupNoLongerSupported("[PortalMpc] Generate is no longer supported for this version of MPC. Please use `version = \"v6\"`.")
    }

    try await walletModificationOperationGuard.acquire(for: "generateSolanaWallet")

    // A single trace ID is shared across MPC reqId and follow-up API calls for this operation.
    let traceId = generateTraceId()

    var newAddresses: [PortalNamespace: String?]

    do {
      let addresses = try await keychain?.getAddresses() ?? [:]

      guard addresses[.eip155] ?? nil != nil else {
        throw MpcError.unexpectedErrorOnGenerate("\(callerFuncName) - No eip155 wallet found. Please use createWallet() to generate both eip155 and solana wallets for this client.")
      }

      guard addresses[.solana] ?? nil == nil else {
        throw MpcError.unexpectedErrorOnGenerate("\(callerFuncName) - Could not generate Solana wallet as it already exists.")
      }

      usingProgressCallback?(MpcStatus(status: .generatingShare, done: false))

      // Resolved once, right above the binary call, after the local wallet checks.
      let token = try PortalCredentialSupport.resolveToken(self.credentials)

      // generate the ED25519 share
      let ed25519MpcShare = try await self.getSigningShare(.ED25519, reqId: traceId, token: token)

      // create a share object to be stored to keychain
      var generateResponse: PortalMpcGenerateResponse = [:]

      usingProgressCallback?(MpcStatus(status: .parsingShare, done: false))

      let ed25519ShareData = try self.encoder.encode(ed25519MpcShare)
      guard let ed25519ShareString = String(data: ed25519ShareData, encoding: .utf8) else {
        throw MpcError.unexpectedErrorOnGenerate("Unable to stringify ED25519 share.")
      }
      generateResponse["ED25519"] = PortalMpcGeneratedShare(
        id: ed25519MpcShare.signingSharePairId ?? "",
        share: ed25519ShareString
      )

      // Obtain the signing secpk256k1 share
      let shares = try await keychain?.getShares() ?? [:]

      generateResponse["SECP256K1"] = shares["SECP256K1"]

      usingProgressCallback?(MpcStatus(status: .storingShare, done: false))

      // store the shares to keychain
      try await self.keychain?.setShares(generateResponse)

      // Update share statuses
      let shareIds: [String] = generateResponse.values.map { share in
        share.id
      }
      try await self.api?.updateShareStatus(.signing, status: .STORED_CLIENT, sharePairIds: shareIds, traceId: traceId)

      // Reset the metadata in the Keychain
      try await self.api?.refreshClient(traceId: traceId)
      try await self.keychain?.loadMetadata()

      // get addresses from the Keychain.
      newAddresses = try await self.keychain?.getAddresses() ?? [:]

      // Released after the last step that can throw: `catch` releases too, so an earlier release
      // could free a guard that another operation took in between.
      await walletModificationOperationGuard.release()
    } catch {
      await walletModificationOperationGuard.release()
      throw error
    }

    return newAddresses
  }

  /// You should only call this function if you are upgrading from v3 to v4.
  public func generateSolanaWallet(usingProgressCallback: ((MpcStatus) -> Void)? = nil) async throws -> String {
    let result: [PortalNamespace: String?] = try await generateSolanaWallet(callerFuncName: "PortalMpc.generateSolanaWallet()", usingProgressCallback: usingProgressCallback)
    if let newSolanaAddress = result[PortalNamespace.solana], let unwrappedNewSolanaAddress = newSolanaAddress {
      usingProgressCallback?(MpcStatus(status: .done, done: true))
      return unwrappedNewSolanaAddress
    } else {
      throw MpcError.unexpectedErrorOnGenerate("Unable to get the Solana address from keychain.")
    }
  }

  /// You should only call this function if you are upgrading from v3 to v4.
  public func generateSolanaWalletAndBackupShares(backupMethod: BackupMethods, usingProgressCallback: ((MpcStatus) -> Void)? = nil) async throws -> (solanaAddress: String, backupResponse: PortalMpcBackupResponse) {
    // generate solana wallet
    let generateSolanaResult: [PortalNamespace: String?] = try await generateSolanaWallet(callerFuncName: "PortalMpc.generateSolanaWalletAndBackupShares()", usingProgressCallback: usingProgressCallback)
    var solanaAddress: String
    if let newSolanaAddress = generateSolanaResult[PortalNamespace.solana], let unwrappedNewSolanaAddress = newSolanaAddress {
      solanaAddress = unwrappedNewSolanaAddress
    } else {
      throw MpcError.unexpectedErrorOnGenerate("Unable to get the Solana address from keychain.")
    }

    // backup
    let backupResult = try await self.backup(backupMethod, usingProgressCallback: usingProgressCallback)

    return (solanaAddress, backupResult)
  }

  /// Registers `withStorage` for `method` and hands it the API and, for the storages that call
  /// Portal themselves (Passkey, Firebase), the credential. The credential object is injected,
  /// never a token: registration must not resolve anything, and the storage resolves per request
  /// so it follows session rotation like the rest of the SDK. A storage of the wrong type for
  /// `method` is registered as-is rather than crashing.
  public func registerBackupMethod(_ method: BackupMethods, withStorage: PortalStorage) {
    var storage = withStorage
    storage.api = self.api

    if #available(iOS 16, *) {
      if method == .Passkey, let passkeyStorage = storage as? PasskeyStorage {
        passkeyStorage.credentials = self.credentials
      }
    }

    if method == .Firebase {
      if let firebaseStorage = storage as? FirebaseStorage {
        firebaseStorage.credentials = self.credentials
      }
    }

    // `setPasskeyAuthenticationAnchor` only reaches storages registered before it, so a Passkey
    // PRF storage registered afterwards takes the anchor the passkey storage already has. An
    // anchor the storage was given itself is kept.
    if #available(iOS 18.4, *), method == .PasskeyPrf, let prfStorage = storage as? PasskeyPrfStorage, prfStorage.anchor == nil {
      prfStorage.anchor = (self.backupOptions[.Passkey] as? PasskeyStorage)?.anchor
    }

    self.backupOptions[method] = storage
  }

  public func setGDriveConfiguration(clientId: String, backupOption: GDriveBackupOption) throws {
    guard let storage = backupOptions[.GoogleDrive] as? GDriveStorage else {
      throw MpcError.backupMethodNotRegistered("PortalMpc.setGDriveConfig() - Could not find an instance of `GDriveStorage`. Please use `portal.registerBackupMethod()`")
    }

    if case .gdriveFolder(let folderName) = backupOption {
      storage.folder = folderName
    }

    storage.backupOption = backupOption
    storage.clientId = clientId
  }

  public func setGDriveView(_ view: UIViewController) throws {
    guard let storage = backupOptions[.GoogleDrive] as? GDriveStorage else {
      throw MpcError.backupMethodNotRegistered("PortalMpc.setGDriveView() - Could not find an instance of `GDriveStorage`. Please use `portal.registerBackupMethod()`")
    }

    storage.view = view
  }

  public func gDriveSignOut() throws {
    guard let storage = backupOptions[.GoogleDrive] as? GDriveStorage else {
      throw MpcError.backupMethodNotRegistered("PortalMpc.gDriveSignOut() - Could not find an instance of `GDriveStorage`. Please use `portal.registerBackupMethod()`")
    }

    try storage.signOut()
  }

  /// Sets the anchor on every registered passkey storage: the enclave `PasskeyStorage` and, on
  /// iOS 18.4 and later, a `PasskeyPrfStorage`. Throws only when neither is registered. Without
  /// an anchor, `.Passkey` backup, recovery, and eject throw `PasskeyStorageError.noPresentationAnchor`,
  /// and `.PasskeyPrf` ones throw `PortalPasskeyPrfError` with reason `.ceremonyFailed`.
  @available(iOS 16, *)
  public func setPasskeyAuthenticationAnchor(_ anchor: ASPresentationAnchor) throws {
    var didSetAnchor = false

    if let storage = backupOptions[.Passkey] as? PasskeyStorage {
      storage.anchor = anchor
      didSetAnchor = true
    }

    if #available(iOS 18.4, *), let storage = backupOptions[.PasskeyPrf] as? PasskeyPrfStorage {
      storage.anchor = anchor
      didSetAnchor = true
    }

    guard didSetAnchor else {
      throw MpcError.backupMethodNotRegistered("PortalMpc.setPasskeyAuthenticationAnchor() - Could not find an instance of `PasskeyStorage` or `PasskeyPrfStorage`. Please use `portal.registerBackupMethod()`")
    }
  }

  @available(iOS 16, *)
  public func setPasskeyConfiguration(relyingParty: String, webAuthnHost: String) throws {
    guard let storage = backupOptions[.Passkey] as? PasskeyStorage else {
      throw MpcError.backupMethodNotRegistered("PortalMpc.setPasskeyConfiguration() - Could not find an instance of `PasskeyStorage`. Please use `portal.registerBackupMethod()`")
    }

    storage.auth.domain = relyingParty
    storage.relyingParty = relyingParty
    storage.webAuthnHost = "https://" + webAuthnHost
  }

  public func setPassword(_ value: String) throws {
    guard let storage = backupOptions[.Password] as? PasswordStorage else {
      throw MpcError.backupMethodNotRegistered("Could not find an instance of `PasswordStorage`. Please use `portal.registerBackupMethod()`")
    }

    storage.password = value
  }

  public func setPasskeyPrfUser(_ user: PasskeyPrfUser?) throws {
    guard #available(iOS 18.4, *), let storage = backupOptions[.PasskeyPrf] as? PasskeyPrfStorage else {
      throw MpcError.backupMethodNotRegistered("Could not find an instance of `PasskeyPrfStorage`. Please use `portal.registerBackupMethod()`")
    }

    storage.user = user
  }

  /*******************************************
   * Private functions
   *******************************************/

  /// The secret a derived-secret storage (Passkey PRF) backs up with, or `nil` for methods whose
  /// storage generates and stores its own key.
  private func resolveDerivedSecret(_ method: BackupMethods, storage: PortalStorage, traceId: String) async throws -> String? {
    guard let derivedStorage = storage as? PortalDerivedSecretStorage else {
      if method == .PasskeyPrf {
        // The method promises a derived secret; any other storage would fall into the random
        // key path, whose key a Passkey PRF backup never stores.
        throw MpcError.unsupportedStorageMethod
      }
      return nil
    }
    guard method == .PasskeyPrf else {
      // A derived-secret storage registered for another method would back up a share pair
      // labeled with that method that only this passkey can decrypt.
      throw MpcError.unsupportedStorageMethod
    }

    let secret = try await derivedStorage.enroll(traceId: traceId)
    guard !secret.isEmpty else {
      throw MpcError.unexpectedErrorOnBackup("\(method.rawValue) storage returned no secret to back up with.")
    }
    return secret
  }

  /// The single key a Password or Passkey PRF backup was encrypted with, or `nil` for the methods
  /// whose keys are stored per backup share pair and tried by `decryptBackupShares`.
  private func readSingleKey(from storage: PortalStorage, method: BackupMethods, traceId: String) async throws -> String? {
    guard method == .Password || method == .PasskeyPrf || storage is PortalDerivedSecretStorage else {
      return nil
    }
    return try await self.readKey(from: storage, method: method, traceId: traceId)
  }

  /// The key a backup was encrypted with. A derived-secret storage (Passkey PRF) gets the
  /// operation's trace ID, so its Portal API calls are traced with the rest of the operation.
  /// Applies the same rule as `resolveDerivedSecret`, so a storage registered for the wrong method
  /// fails here, before any prompt, rather than after the user answered one.
  private func readKey(from storage: PortalStorage, method: BackupMethods, traceId: String) async throws -> String {
    guard let derivedStorage = storage as? PortalDerivedSecretStorage else {
      if method == .PasskeyPrf {
        // A Passkey PRF backup was encrypted with a derived secret no other storage can read.
        throw MpcError.unsupportedStorageMethod
      }
      return try await storage.read()
    }
    guard method == .PasskeyPrf else {
      // A derived-secret storage registered for another method would prompt for a passkey that
      // backup never used for it.
      throw MpcError.unsupportedStorageMethod
    }
    return try await derivedStorage.read(traceId: traceId)
  }

  /// Builds the `PortalMpcError` for a binary error result and, when the MPC service rejected the
  /// credential (`AUTH_FAILED`), reports it to the credentials layer before the error is thrown.
  /// The binary is not behind the transport's 401 hook, so this is the MPC path's single
  /// reporting point; `context` names the operation for the log line only.
  ///
  /// `rejectedToken` is the token the binary was handed for this operation. The report is skipped
  /// when the credential no longer holds it — it rotated in place while the binary ran, and the
  /// replacement was never rejected. `nil` is for the eject calls, which hand the binary no token:
  /// with nothing to compare, the rejection is attributed to the credential as before.
  private func mpcError(from error: PortalError, rejectedToken: String?, context: String) -> PortalMpcError {
    let mpcError = PortalMpcError(error)
    if mpcError.isAuthFailure {
      if let rejectedToken {
        PortalCredentialSupport.reportUnauthorizedAndLog(self.credentials, rejectedToken: rejectedToken, context: context)
      } else {
        PortalCredentialSupport.reportUnauthorizedAndLog(self.credentials, context: context)
      }
    }
    return mpcError
  }

  private func getBackupShare(
    _ forCurve: PortalCurve,
    withMethod: BackupMethods,
    andSigningShare: String,
    reqId: String?,
    token: String
  ) async throws -> MpcShare {
    let mpcShare = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<MpcShare, Error>) in
      Task {
        do {
          // Stringify the MPC metadata.
          var metadata = self.mpcMetadata
          metadata.curve = forCurve
          metadata.backupMethod = withMethod.rawValue
          metadata.isMultiBackupEnabled = self.featureFlags?.isMultiBackupEnabled
          metadata.reqId = reqId

          let mpcMetadataString = try metadata.jsonString()

          let response = forCurve == .ED25519
            ? await self.mobile.MobileBackupEd25519(token, self.host, andSigningShare, self.apiHost, mpcMetadataString)
            : await self.mobile.MobileBackupSecp256k1(token, self.host, andSigningShare, self.apiHost, mpcMetadataString)

          // Parse the backup share.
          let jsonData = response.data(using: .utf8)!
          let rotateResult: RotateResult = try JSONDecoder().decode(RotateResult.self, from: jsonData)

          // Throw if there is an error getting the backup share.
          if let error = rotateResult.error, error.isValid() {
            continuation.resume(throwing: self.mpcError(from: error, rejectedToken: token, context: "PortalMpc.getBackupShare"))
            return
          }

          // Attach the backup share to the signing share JSON.
          let backupShare = rotateResult.data!.share

          continuation.resume(returning: backupShare)
        } catch {
          continuation.resume(throwing: error)
          return
        }
      }
    }

    return mpcShare
  }

  private func getSigningShare(_ forCurve: PortalCurve, reqId: String?, token: String) async throws -> MpcShare {
    let mpcShare = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<MpcShare, Error>) in
      Task {
        do {
          // Stringify the MPC metadata.
          var metadata = self.mpcMetadata
          metadata.curve = forCurve
          metadata.reqId = reqId

          let mpcMetadataString = try metadata.jsonString()
          let response = forCurve == .ED25519
            ? await self.mobile.MobileGenerateEd25519(token, self.host, self.apiHost, mpcMetadataString)
            : await self.mobile.MobileGenerateSecp256k1(token, self.host, self.apiHost, mpcMetadataString)

          // Parse the backup share.
          let jsonData = response.data(using: .utf8)!
          let rotateResult: RotateResult = try JSONDecoder().decode(RotateResult.self, from: jsonData)

          // Throw if there is an error getting the backup share.
          if let error = rotateResult.error, error.isValid() {
            self.logger.error("Error generating \(forCurve.rawValue) share: \(rotateResult.error?.message ?? "")")
            continuation.resume(throwing: self.mpcError(from: error, rejectedToken: token, context: "PortalMpc.getSigningShare"))
            return
          }

          let signingShare = rotateResult.data!.share

          continuation.resume(returning: signingShare)
        } catch {
          self.logger.error("Error generating \(forCurve.rawValue) share: \(error.localizedDescription)")
          continuation.resume(throwing: error)
          return
        }
      }
    }

    return mpcShare
  }

  private func formatShares(sharesJSONString: String) async throws -> PortalMpcGenerateResponse {
    let formattedSharesString = self.mobile.MobileFormatShares(sharesJSONString)

    guard let jsonData = formattedSharesString.data(using: .utf8) else {
      throw MpcError.unableToDecodeShare
    }

    do {
      let result = try JSONDecoder().decode(FormatShareResponse.self, from: jsonData)

      if let error = result.error {
        throw MpcError.unexpectedErrorOnRecover("Error formatting shares: \(String(describing: error.message))")
      }

      guard let data = result.data else {
        throw MpcError.unexpectedErrorOnRecover("No data returned from MobileFormatShares")
      }

      return data
    } catch {
      self.logger.error("[PortalMpc] Error decoding formatted shares: \(error)")
      throw MpcError.unableToDecodeShare
    }
  }

  private func recoverSigningShare(_ forCurve: PortalCurve, withMethod: BackupMethods, andBackupShare: String, reqId: String?, token: String) async throws -> MpcShare {
    let mpcShare = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<MpcShare, Error>) in
      Task {
        do {
          // Stringify the MPC metadata.
          var metadata = self.mpcMetadata
          metadata.curve = forCurve
          metadata.backupMethod = withMethod.rawValue
          metadata.isMultiBackupEnabled = self.featureFlags?.isMultiBackupEnabled
          metadata.reqId = reqId

          let mpcMetadataString = try metadata.jsonString()

          let response = forCurve == .ED25519
            ? await self.mobile.MobileRecoverSigningEd25519(token, self.host, andBackupShare, self.apiHost, mpcMetadataString)
            : await self.mobile.MobileRecoverSigningSecp256k1(token, self.host, andBackupShare, self.apiHost, mpcMetadataString)

          // Parse the backup share.
          let jsonData = response.data(using: .utf8)!
          let rotateResult: RotateResult = try JSONDecoder().decode(RotateResult.self, from: jsonData)

          // Throw if there is an error getting the backup share.
          if let error = rotateResult.error, error.isValid() {
            continuation.resume(throwing: self.mpcError(from: error, rejectedToken: token, context: "PortalMpc.recoverSigningShare"))
            return
          }

          let signingShare = rotateResult.data!.share

          continuation.resume(returning: signingShare)
        } catch {
          continuation.resume(throwing: error)
          return
        }
      }
    }

    return mpcShare
  }

  /*******************************************
   * Deprecated functions
   *******************************************/

  /// Creates a backup share, encrypts it, and stores the private key in cloud storage.
  /// - Parameters:
  ///   - method: Either gdrive or icloud.
  ///   - completion: The callback which includes the cipherText of the backed up share.
  @available(*, deprecated, renamed: "backup", message: "Please use the async/await implementation of backup().")
  public func backup(
    method: BackupMethods.RawValue,
    backupConfigs: BackupConfigs? = nil,
    completion: @escaping (Result<String>) -> Void,
    progress: ((MpcStatus) -> Void)? = nil
  ) {
    Task {
      do {
        let backupMethod = BackupMethods(rawValue: method)!
        if backupMethod == .Password, let storage = backupOptions[backupMethod] as? PasswordStorage {
          storage.password = backupConfigs?.passwordStorage?.password
        }

        let response = try await backup(backupMethod, usingProgressCallback: progress)

        completion(Result(data: response.cipherText))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  /// Generates a MPC wallet and signing share for a client.
  /// - Returns: The address of the newly created MPC wallet.
  @available(*, deprecated, renamed: "backup", message: "Please use the async/await implementation of generate().")
  public func generate(completion: @escaping (Result<String>) -> Void, progress: ((MpcStatus) -> Void)? = nil) {
    Task {
      do {
        _ = try await self.generate(withProgressCallback: progress)
        guard let address = try await keychain?.getAddress("eip155:1") else {
          throw PortalKeychain.KeychainError.noAddressesFound
        }
        completion(Result(data: address))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  /// Uses the org and client backup shares to return the private key
  ///  - Parameters:
  ///    - cipherText: the cipherText of the client's backup share
  ///    - method: The specific backup storage option.
  ///    - orgShare: the stringified version of the organization's backup share
  @available(*, deprecated, renamed: "ejectPrivateKey", message: "Please use eject() instead.")
  public func ejectPrivateKey(
    clientBackupCiphertext: String,
    method: BackupMethods.RawValue,
    backupConfigs: BackupConfigs? = nil,
    orgBackupShare: String,
    completion: @escaping (Result<String>) -> Void
  ) {
    Task {
      do {
        let backupMethod = BackupMethods(rawValue: method)!
        if backupMethod == .Password, let storage = backupOptions[backupMethod] as? PasswordStorage {
          storage.password = backupConfigs?.passwordStorage?.password
        }
        let addresses = try await eject(backupMethod, withCipherText: clientBackupCiphertext, andOrganizationBackupShare: orgBackupShare)

        guard let eip155PrivateKey = addresses[.eip155] else {
          throw MpcError.unableToEjectWallet("No EIP155 private key found.")
        }

        completion(Result(data: eip155PrivateKey))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  /// Uses the backup share to create a new signing share.
  /// - Parameters:
  ///   - cipherText: the cipherText of the backup share (should be passed in from the custodian).
  ///   - method: The specific backup storage option.
  ///   - completion: The callback which includes the wallet's address.
  @available(*, deprecated, renamed: "recover", message: "Please use the async/await implementation of recover().")
  public func recover(
    cipherText: String,
    method: BackupMethods.RawValue,
    backupConfigs: BackupConfigs? = nil,
    completion: @escaping (Result<String>) -> Void,
    progress: ((MpcStatus) -> Void)? = nil
  ) {
    Task {
      do {
        let backupMethod = BackupMethods(rawValue: method)!
        if backupMethod == .Password, let storage = backupOptions[backupMethod] as? PasswordStorage {
          storage.password = backupConfigs?.passwordStorage?.password
        }

        _ = try await self.recover(backupMethod, withCipherText: cipherText, usingProgressCallback: progress)

        guard let address = try await keychain?.getAddress("eip155:1") else {
          throw PortalKeychain.KeychainError.noAddressesFound
        }
        completion(Result(data: address))
      } catch {
        completion(Result(error: error))
      }
    }
  }
}

public enum MpcStatuses: String {
  case decryptingShare = "Decrypting share"
  case done = "Done"
  case encryptingShare = "Encrypting share"
  case generatingShare = "Generating share"
  case parsingShare = "Parsing share"
  case readingShare = "Reading share"
  case recoveringBackupShare = "Recovering backup share"
  case recoveringSigningShare = "Recovering signing share"
  case storingShare = "Storing share"
}

/// A list of errors MPC can throw.
public enum MpcError: LocalizedError, Equatable {
  case addressNotFound(_ message: String)
  /// Portal accepted this backup's share pairs but does not list them as the active backup: a
  /// newer backup may have replaced them, or Portal's reads may still lag. Keep both this and the
  /// previous cipher text, since recovery uses the one stored for the active backup, and run the
  /// backup again. The associated value lists the pair ids.
  case backupCompletionNotConfirmed(_ backupSharePairIds: String)
  case backupMethodNotRegistered(_ message: String)
  case backupNoLongerSupported(_ message: String)
  /// The decrypted backup belongs to share pairs that are not completed, such as those of a
  /// backup that never completed. The associated value lists the pair ids.
  case backupSharePairNotActive(_ backupSharePairIds: String)
  case clientInformationUnavailable
  case failedToEncryptClientBackupShare(_ message: String)
  case failedToGetBackupFromStorage
  case failedToRecoverBackup(_ message: String)
  case failedToStoreClientBackupShareKey(_ message: String)
  case failedToValidateBackupMethod
  case generateNoLongerSupported(_ message: String)
  case noBackupCipherTextFound
  case noOrganizationShareFound(_ message: String = "No organization share found.")
  case noSigningSharePresent
  case noValidBackupFound
  case recoverNoLongerSupported(_ message: String)
  case signingRecoveryError(_ message: String)
  case unableToAuthenticate
  case unableToDecodeShare
  /// The MPC backup returned no backup share pair id for the curve.
  case unableToDeriveBackupSharePairId(_ curve: String)
  case unableToEjectWallet(String)
  case unableToRetrieveClient(String)
  case unableToStoreClientCipherText
  case unableToWriteToKeychain
  case unexpectedErrorOnBackup(_ message: String)
  case unexpectedErrorOnDecrypt(_ message: String)
  case unexpectedErrorOnEject(_ message: String)
  case unexpectedErrorOnEncrypt(_ message: String)
  case unexpectedErrorOnGenerate(_ message: String)
  case unexpectedErrorOnRecover(_ message: String)
  case unexpectedErrorOnSign(_ message: String)
  case unsupportedStorageMethod
  case unwrappingAddress
  case walletModificationAlreadyInProgress
}

/// A list of errors RSA can throw.
public enum RsaError: LocalizedError {
  case unableToCreatePrivateKey(message: String)
  case incompatibleKeyWithAlgorithm
  case dataIsTooLongForKey
  case unableToGetPublicKey
  case incorrectCipherTextFormat
}

public enum JSONParseError: LocalizedError {
  case stringToDataConversionFailed
  case jsonDecodingFailed
}

public enum ReadSigningSharePairIdError: LocalizedError {
  case noSigningSharePairIdFound
}
