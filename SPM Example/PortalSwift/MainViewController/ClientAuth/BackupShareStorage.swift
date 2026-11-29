//
//  BackupShareStorage.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

import Foundation
import PortalSwift

/// Where a client backup share's ciphertext is kept.
///
/// Two destinations, and a session can have neither. The demo custodian addresses backups by
/// the `exchangeUserId` *it* issued — a custodian login gets one at signup, a Client Auth
/// session only by registering — so a session whose registration failed has no custodian
/// destination. Portal keeps backups itself only when the environment enables it.
enum BackupShareStorage: Equatable {
  /// Portal keeps the ciphertext, because the environment has backup-with-Portal enabled.
  case portal
  /// The demo custodian keeps the ciphertext, addressed by the exchange user it issued.
  case custodian(exchangeUserId: String)
}

/// The one sentence a tester sees when a backup has nowhere to go. Names both halves of the
/// condition, because either one alone would have been enough to make the backup work.
let NO_BACKUP_STORAGE_ERROR =
  "Nowhere to store the client backup share: this session has no exchange user, and "
    + "backup-with-Portal is not enabled for its environment"

/// Thrown when there is no destination.
///
/// A named type rather than a bare `PortalExampleAppError` so a caller can tell it from an MPC
/// failure and *not* report a backup-share failure to Portal for a backup that never started.
struct NoBackupShareStorageError: LocalizedError, Equatable {
  var errorDescription: String? { NO_BACKUP_STORAGE_ERROR }
}

/// Decides where the ciphertext will go, and **must run before `backupWallet()`**.
///
/// MPC backup registers a backup share pair on the backend as it runs. Discovering afterwards
/// that there is nowhere to keep the ciphertext leaves that pair orphaned and the only copy of
/// the ciphertext unpersisted — a wallet that reports itself as backed up with no recoverable
/// backup behind it. Resolving first turns that into a refusal with a reason. The same call
/// guards `recoverWallet()`, where a blank exchange user would otherwise be interpolated into
/// `/mobile//cipher-text/fetch`.
///
/// Client Auth is what makes this reachable. Custodian signup always issues an
/// `exchangeUserId`, so before Client Auth the destination could not be missing. Adoption
/// deliberately continues when custodian registration fails — a demo-server outage must not
/// block a login — which leaves a signed-in session holding no exchange user and every backup
/// control live.
///
/// **The precedence deliberately differs from the React Native example**, which prefers a
/// custodian exchange user and consults the environment only as a fallback. Here the
/// environment flag is checked first, because that is the rule every existing call site already
/// implements (`client.environment?.backupWithPortalEnabled != true`) and because the example's
/// `BACKUP_WITH_PORTAL` build flag selects a custodian backend on that same flag. Reversing it
/// would route a backup-with-Portal environment's ciphertext at the custodian instead.
///
/// The order of the two refusals matters too: "nothing to store anywhere" outranks the config
/// complaint, because a blank exchange user makes the build flag irrelevant — there is no
/// custodian destination to have been built against the wrong PortalEx instance.
///
/// - Parameters:
///   - exchangeUserId: the custodian's id for this user, or `nil`/blank when there is none.
///   - isBackupWithPortalEnabled: the runtime `client.environment?.backupWithPortalEnabled`.
///   - isBuiltWithBackupWithPortal: the build-time `BACKUP_WITH_PORTAL` flag, which chose the
///     PortalEx instance and API key this build talks to.
/// - Throws: `NoBackupShareStorageError` when neither destination exists, or
///   `PortalExampleAppError.backupConfigMismatch` when a custodian destination is the answer
///   but this build is wired to the other PortalEx instance.
func resolveBackupShareStorage(
  exchangeUserId: String?,
  isBackupWithPortalEnabled: Bool,
  isBuiltWithBackupWithPortal: Bool
) throws -> BackupShareStorage {
  if isBackupWithPortalEnabled {
    // Only `.custodian` is refused under a mismatch: a Portal-managed backup never touches
    // PortalEx, so which instance this build was wired to cannot make it wrong.
    return .portal
  }

  guard let exchangeUserId, !exchangeUserId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
    throw NoBackupShareStorageError()
  }

  guard !isBuiltWithBackupWithPortal else {
    throw PortalExampleAppError.backupConfigMismatch(
      backupConfigMismatchMessage(
        environmentFlag: false,
        isBuiltWithBackupWithPortal: true
      )
    )
  }

  return .custodian(exchangeUserId: exchangeUserId)
}

/// The custodian path a recover reads the ciphertext from, or `nil` for a Portal-managed share.
///
/// `nil` is the whole point of the return type: `recoverWallet` passes an empty ciphertext for a
/// `.portal` session, because Portal already holds the share and there is no custodian to ask.
/// Building the path here rather than at the call site is what keeps a blank exchange user out
/// of `/mobile//cipher-text/fetch` — the only way to get a `.custodian` is through
/// `resolveBackupShareStorage`, which refuses a blank id.
///
/// With `backupSharePairId`, the custodian returns the cipher text stored for that backup share
/// pair; without it, one stored for the method, in no defined order.
func custodianCipherTextFetchPath(
  for storage: BackupShareStorage,
  backupMethod: BackupMethods,
  backupSharePairId: String? = nil
) -> String? {
  switch storage {
  case .portal:
    return nil
  case let .custodian(exchangeUserId):
    let path = "/mobile/\(exchangeUserId)/cipher-text/fetch?backupMethod=\(backupMethod.rawValue)"
    guard let backupSharePairId,
          let encodedPairId = backupSharePairId.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
    else {
      return path
    }
    return "\(path)&backupSharePairId=\(encodedPairId)"
  }
}

/// The backup share pair whose cipher text recovers the active backup for `backupMethod`: the
/// SECP256K1 wallet's completed pair, then any other wallet's. Every pair of one backup holds
/// the same cipher text, and Portal keeps the previous backup active until a new one completes.
func activeBackupSharePairId(in client: ClientResponse, for backupMethod: BackupMethods) -> String? {
  activeBackupSharePairId(in: client, for: backupMethod, curve: .SECP256K1)
    ?? client.wallets.lazy.compactMap { wallet in
      wallet.backupSharePairs.first { $0.status == .completed && $0.backupMethod == backupMethod }?.id
    }.first
}

/// The completed backup share pair for `backupMethod` of the `curve` wallet: the pair of the
/// active backup on that curve.
func activeBackupSharePairId(in client: ClientResponse, for backupMethod: BackupMethods, curve: PortalCurve) -> String? {
  client.wallets.lazy
    .filter { $0.curve == curve }
    .compactMap { wallet in
      wallet.backupSharePairs.first { $0.status == .completed && $0.backupMethod == backupMethod }?.id
    }.first
}

/// Whether a custodian request failed with a 404, which this demo custodian answers when it has
/// nothing stored under a backup share pair.
private func isNotFound(_ error: Error) -> Bool {
  guard case let .clientError(message, _) = error as? PortalRequestsError else {
    return false
  }
  return message.hasPrefix("404")
}

/// Stores the cipher text at the demo custodian once per backup share pair the backup created.
///
/// The custodian keys cipher texts by backup method and pair, so the cipher text of the backup
/// that is still active is never replaced: if this backup is interrupted before its storage
/// callback completes it, the previous backup stays recoverable. Without pair ids it stores one
/// cipher text for the method, as before.
@discardableResult
func storeCipherTextAtCustodian(
  _ cipherText: String,
  backupMethod: BackupMethods,
  backupSharePairIds: [String],
  exchangeUserId: String,
  custodianServerUrl: String,
  requests: PortalRequestsProtocol
) async throws -> String? {
  guard let url = URL(string: "\(custodianServerUrl)/mobile/\(exchangeUserId)/cipher-text") else {
    throw URLError(.badURL)
  }

  struct ResponseType: Decodable {
    let message: String?
  }

  var message: String?
  let pairIds: [String?] = backupSharePairIds.isEmpty ? [nil] : backupSharePairIds
  for backupSharePairId in pairIds {
    var payload = [
      "backupMethod": backupMethod.rawValue,
      "cipherText": cipherText
    ]
    payload["backupSharePairId"] = backupSharePairId
    let request = PortalAPIRequest.custodian(url: url, method: .post, payload: payload)
    message = try await requests.execute(request: request, mappingInResponse: ResponseType.self).message
  }
  return message
}

/// Reads the cipher text of the active backup from the demo custodian, or `nil` when Portal
/// keeps it.
///
/// Pass a client read fresh (`portal.api.getClient()`), because the SDK recovers with the key of
/// the backup Portal lists as active right now. A custodian that has no cipher text for that pair
/// (one stored before cipher texts were keyed by pair) answers 404, and only then is the
/// method's cipher text read instead; any other failure is thrown.
func fetchCipherTextFromCustodian(
  storage: BackupShareStorage,
  backupMethod: BackupMethods,
  client: ClientResponse,
  custodianServerUrl: String,
  requests: PortalRequestsProtocol
) async throws -> String? {
  guard let byMethodPath = custodianCipherTextFetchPath(for: storage, backupMethod: backupMethod) else {
    return nil
  }

  func fetch(_ path: String) async throws -> String {
    guard let url = URL(string: "\(custodianServerUrl)\(path)") else {
      throw URLError(.badURL)
    }
    let request = PortalAPIRequest.custodian(url: url)
    return try await requests.execute(request: request, mappingInResponse: CipherTextResult.self).cipherText
  }

  if let backupSharePairId = activeBackupSharePairId(in: client, for: backupMethod),
     let byPairPath = custodianCipherTextFetchPath(for: storage, backupMethod: backupMethod, backupSharePairId: backupSharePairId)
  {
    do {
      return try await fetch(byPairPath)
    } catch where isNotFound(error) {
      // Stored before cipher texts were keyed by pair: read the method's instead.
    }
  }

  return try await fetch(byMethodPath)
}

/// The custodian shares a self-managed eject needs, all from the active backup.
///
/// The cipher text and the SECP256K1 organization share are read by the SECP256K1 wallet's active
/// pair, and the ED25519 organization share, with `includeSolanaShare`, by the ED25519 wallet's.
/// The custodian keeps every backup's shares, so reading by backup method alone can return those
/// of a re-backup that never completed. If it has nothing for one of the pairs (a 404, for shares
/// stored before they were keyed by pair), every share is read by backup method instead, so an
/// eject never combines shares of two backups. The Solana share is optional: a failure to read it
/// leaves it `nil`.
func fetchEjectSharesFromCustodian(
  exchangeUserId: String,
  backupMethod: BackupMethods,
  client: ClientResponse,
  includeSolanaShare: Bool,
  custodianServerUrl: String,
  requests: PortalRequestsProtocol
) async throws -> (cipherText: String, organizationShare: String, organizationSolanaShare: String?) {
  func fetch<Response: Decodable>(_ path: String, as _: Response.Type) async throws -> Response {
    guard let url = URL(string: "\(custodianServerUrl)\(path)") else {
      throw URLError(.badURL)
    }
    return try await requests.execute(request: PortalAPIRequest.custodian(url: url), mappingInResponse: Response.self)
  }

  func pairQuery(_ backupSharePairId: String?) throws -> String {
    guard let backupSharePairId else {
      return ""
    }
    guard let encodedPairId = backupSharePairId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
      throw URLError(.badURL)
    }
    return "&backupSharePairId=\(encodedPairId)"
  }

  func cipherText(_ backupSharePairId: String?) async throws -> String {
    let path = try "/mobile/\(exchangeUserId)/cipher-text/fetch?backupMethod=\(backupMethod.rawValue)\(pairQuery(backupSharePairId))"
    return try await fetch(path, as: CipherTextResult.self).cipherText
  }

  func organizationShare(_ curve: PortalCurve, _ backupSharePairId: String?) async throws -> String {
    let path = try "/mobile/\(exchangeUserId)/org-share/fetch?backupMethod=\(backupMethod.rawValue)-\(curve.rawValue)\(pairQuery(backupSharePairId))"
    return try await fetch(path, as: OrgShareResult.self).orgShare
  }

  if let secp256k1PairId = activeBackupSharePairId(in: client, for: backupMethod, curve: .SECP256K1) {
    do {
      let secp256k1Share = try await organizationShare(.SECP256K1, secp256k1PairId)
      let activeCipherText = try await cipherText(secp256k1PairId)
      var solanaShare: String?
      if includeSolanaShare, let ed25519PairId = activeBackupSharePairId(in: client, for: backupMethod, curve: .ED25519) {
        do {
          solanaShare = try await organizationShare(.ED25519, ed25519PairId)
        } catch where !isNotFound(error) {
          // Optional: the eject goes ahead without the Solana share. A 404 reads every share by
          // backup method below.
        }
      }
      return (activeCipherText, secp256k1Share, solanaShare)
    } catch where isNotFound(error) {
      // Stored before shares were keyed by pair: read every share by backup method instead.
    }
  }

  let secp256k1Share = try await organizationShare(.SECP256K1, nil)
  let methodCipherText = try await cipherText(nil)
  let solanaShare = includeSolanaShare ? try? await organizationShare(.ED25519, nil) : nil
  return (methodCipherText, secp256k1Share, solanaShare)
}
