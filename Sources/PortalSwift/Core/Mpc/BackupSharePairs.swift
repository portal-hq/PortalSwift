//
//  BackupSharePairs.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

import Foundation

/// Whether Portal lists a backup's share pairs as the active backup for its method.
enum BackupCompletion: Equatable {
  /// Every pair of the backup is the completed pair for the method.
  case completed
  /// Portal answered, and at least one pair of the backup is not the completed one.
  case incomplete
  /// Portal could not be read, so the completion is neither confirmed nor denied.
  case unknown
}

/// The completed backup share pair of one wallet for a backup method.
struct ActiveBackupSharePair: Equatable {
  let id: String
  let walletId: String
  let curve: PortalCurve
}

/// Reads backup share pairs from the client and from decrypted backup shares.
///
/// Portal keeps the previous backup active until every curve's pair of a newer backup is
/// completed, and `GET /api/v3/clients/me` lists only that active pair per wallet and method.
/// Recovery works only when the cipher text and the stored key come from the same backup, so
/// these helpers tie both to the active pairs.
enum BackupSharePairs {
  /// The error id the MPC binary reports when a key does not decrypt the cipher text.
  static let decryptFailedErrorId = "DECRYPT_FAILED"

  private static let shareCurveKeys = ["secp256k1", "SECP256K1", "ed25519", "ED25519"]

  /// The completed backup share pairs for `method`, across every wallet.
  static func activeBackupSharePairIds(in client: ClientResponse, for method: BackupMethods) -> [String] {
    client.wallets.flatMap { wallet in
      wallet.backupSharePairs
        .filter { $0.status == .completed && $0.backupMethod == method }
        .map(\.id)
    }
  }

  /// Every completed backup share pair, whatever its method. Recovery resolves a pair by id
  /// alone, so a backup made with one method can be recovered through another.
  static func completedBackupSharePairIds(in client: ClientResponse) -> [String] {
    client.wallets.flatMap { wallet in
      wallet.backupSharePairs
        .filter { $0.status == .completed }
        .map(\.id)
    }
  }

  /// The completed backup share pair for `method` of each wallet, the SECP256K1 wallet's first.
  static func activeBackupSharePairs(in client: ClientResponse, for method: BackupMethods) -> [ActiveBackupSharePair] {
    let wallets = client.wallets.filter { $0.curve == .SECP256K1 } + client.wallets.filter { $0.curve != .SECP256K1 }

    return wallets.compactMap { wallet in
      guard let pair = wallet.backupSharePairs.first(where: { $0.status == .completed && $0.backupMethod == method }) else {
        return nil
      }
      return ActiveBackupSharePair(id: pair.id, walletId: wallet.id, curve: wallet.curve)
    }
  }

  /// The pair whose cipher text recovers the backup: the SECP256K1 wallet's, then any other
  /// wallet's. Every pair of one backup stores the same cipher text.
  static func activeCipherTextBackupSharePair(in client: ClientResponse, for method: BackupMethods) -> ActiveBackupSharePair? {
    activeBackupSharePairs(in: client, for: method).first
  }

  /// Whether Portal lists every one of `backupSharePairIds` as the completed pair for `method`.
  static func completion(of backupSharePairIds: [String], for method: BackupMethods, in client: ClientResponse) -> BackupCompletion {
    guard !backupSharePairIds.isEmpty else {
      return .unknown
    }

    let activeIds = Set(activeBackupSharePairIds(in: client, for: method))
    return backupSharePairIds.allSatisfy(activeIds.contains) ? .completed : .incomplete
  }

  /// The backup share pair ids the MPC binary recovers with: the `backupSharePairId` inside each
  /// curve's share, or of the payload itself when it is a legacy single share.
  ///
  /// A share arrives as an object (Android and React Native), a JSON string (iOS) or
  /// base64-encoded JSON (Web). A curve entry whose share cannot be parsed falls back to the
  /// entry's `id`. Empty when the plaintext is not a JSON object.
  static func decryptedBackupSharePairIds(_ plaintext: String) -> [String] {
    decryptedBackupSharePairIdsByCurve(plaintext).map(\.id)
  }

  /// The pair ids of `decryptedBackupSharePairIds`, with the curve of each. A legacy single share
  /// is a SECP256K1 share.
  static func decryptedBackupSharePairIdsByCurve(_ plaintext: String) -> [(curve: PortalCurve, id: String)] {
    guard let shares = jsonObject(plaintext) else {
      return []
    }

    let curveKeys = shareCurveKeys.filter { shares[$0] != nil }
    if curveKeys.isEmpty {
      return nonEmptyString(shares["backupSharePairId"]).map { [(curve: .SECP256K1, id: $0)] } ?? []
    }

    return curveKeys.compactMap { curveKey in
      guard let entry = shares[curveKey] as? [String: Any],
            let curve = PortalCurve(rawValue: curveKey.uppercased())
      else {
        return nil
      }

      let id: String?
      if let share = parseShare(entry["share"]) {
        id = nonEmptyString(share["backupSharePairId"])
      } else {
        id = nonEmptyString(entry["id"])
      }
      return id.map { (curve: curve, id: $0) }
    }
  }

  /// Rejects decrypted shares whose pairs are not completed, such as those of a newer backup
  /// that never completed. Pairs named after a wallet are the wallet-level legacy backup, which
  /// Portal can report as incomplete while it stays recoverable, so they are not checked; neither
  /// are shares that name no pair.
  ///
  /// With `curves`, only the shares of those curves are checked, for an operation that uses only
  /// them, such as an eject of the SECP256K1 wallet.
  static func assertActiveBackupSharePair(
    _ plaintext: String,
    in client: ClientResponse,
    curves: Set<PortalCurve>? = nil
  ) throws {
    let walletIds = Set(client.wallets.map(\.id))
    let backupSharePairIds = decryptedBackupSharePairIdsByCurve(plaintext)
      .filter { curves?.contains($0.curve) ?? true }
      .map(\.id)
      .filter { !walletIds.contains($0) }
    guard !backupSharePairIds.isEmpty else {
      return
    }

    let completedIds = Set(completedBackupSharePairIds(in: client))
    let inactiveIds = backupSharePairIds.filter { !completedIds.contains($0) }
    if !inactiveIds.isEmpty {
      throw MpcError.backupSharePairNotActive(inactiveIds.joined(separator: ", "))
    }
  }

  /// A wrong key. Any other decrypt failure is not a reason to try another key.
  static func isDecryptFailure(_ error: Error) -> Bool {
    (error as? PortalMpcError)?.id == decryptFailedErrorId
  }

  /// Whether a stored value can be a backup encryption key: a non-empty, even-length hex string.
  ///
  /// The MPC binary has generated 32-byte keys (64 hex characters) since it took over
  /// encryption; any other hex length still reaches the binary, which reports a wrong-length key
  /// as `DECRYPT_FAILED`, so no key that could decrypt is skipped. Anything else is rejected by
  /// the binary as a bad request, which would end the search.
  static func isBackupKeyCandidate(_ value: String) -> Bool {
    let scalars = value.unicodeScalars
    return !scalars.isEmpty && scalars.count % 2 == 0 && scalars.allSatisfy { scalar in
      ("0" ... "9").contains(scalar) || ("a" ... "f").contains(scalar) || ("A" ... "F").contains(scalar)
    }
  }

  // MARK: - Parsing

  private static func jsonObject(_ text: String) -> [String: Any]? {
    guard let data = text.data(using: .utf8) else {
      return nil
    }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
  }

  private static func parseShare(_ share: Any?) -> [String: Any]? {
    if let object = share as? [String: Any] {
      return object
    }
    guard let text = share as? String else {
      return nil
    }
    if let object = jsonObject(text) {
      return object
    }
    guard let data = base64Data(text), let decoded = String(data: data, encoding: .utf8) else {
      return nil
    }
    return jsonObject(decoded)
  }

  private static func base64Data(_ text: String) -> Data? {
    var base64 = text
    let remainder = base64.count % 4
    if remainder > 0 {
      base64.append(String(repeating: "=", count: 4 - remainder))
    }
    return Data(base64Encoded: base64)
  }

  private static func nonEmptyString(_ value: Any?) -> String? {
    guard let string = value as? String, !string.isEmpty, string != "<nil>" else {
      return nil
    }
    return string
  }
}

extension PortalRequestsError {
  /// The HTTP status code of a client or server error, read from the `"<status> - <body>"`
  /// message `PortalRequests` builds. Nil for every other case.
  var httpStatusCode: Int? {
    switch self {
    case let .clientError(message, _), let .internalServerError(message, _):
      guard let status = message.components(separatedBy: " - ").first else {
        return nil
      }
      return Int(status.trimmingCharacters(in: .whitespaces))
    case .unauthorized:
      return 401
    default:
      return nil
    }
  }
}
