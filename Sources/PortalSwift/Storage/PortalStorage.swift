//
//  PortalStorage.swift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import Foundation

public enum StorageError: LocalizedError {
  case mustExtendStorageClass
}

/// Responsible for CRUD actions for items in the specified storage.
open class Storage {
  public init() {}
  /// Deletes an item in storage.
  /// - Parameter completion: Resolves as a Result<Bool>.
  /// - Returns: Void
  @available(*, deprecated, renamed: "delete", message: "Please use the async/await implementation of delete().")
  open func delete(completion: @escaping (Result<Bool>) -> Void) {
    completion(Result(error: StorageError.mustExtendStorageClass))
  }

  /// Reads an item from storage.
  /// - Parameter completion: Resolves as a Result<String>, which includes the value from storage for the specified key.
  /// - Returns: Void
  @available(*, deprecated, renamed: "read", message: "Please use the async/await implementation of read().")
  open func read(completion: @escaping (Result<String>) -> Void) {
    completion(Result(error: StorageError.mustExtendStorageClass))
  }

  /// Writes an item to storage.
  /// - Parameter completion: Resolves as a Result<Bool>.
  /// - Returns: Void
  open func write(privateKey _: String, completion: @escaping (Result<Bool>) -> Void) {
    completion(Result(error: StorageError.mustExtendStorageClass))
  }
}

public protocol PortalStorage {
  var api: PortalApiProtocol? { get set }
  var encryption: PortalEncryptionProtocol { get }

  func decrypt(_ value: String, withKey: String) async throws -> String
  func delete() async throws -> Bool
  func encrypt(_ value: String) async throws -> EncryptData
  func read() async throws -> String
  func validateOperations() async throws -> Bool
  func write(_ value: String) async throws -> Bool

  /// Writes the encryption key of a backup, labelled with the backup share pair ids that backup
  /// created (one per curve), so storage can keep the keys of different backups apart.
  ///
  /// Portal keeps the previous backup active until the new one completes. A storage that keeps
  /// the previous backup's key next to the new one leaves that backup recoverable when a
  /// re-backup is interrupted. Defaults to `write(_:)`, which replaces the single stored key.
  func write(_ value: String, backupSharePairIds: [String]) async throws -> Bool

  /// Returns the first stored key that `matches` accepts, or nil when keys were found but none
  /// was accepted. Recovery uses it to find the key of the active backup, whose pair ids are
  /// `backupSharePairIds`, among every key the storage holds.
  ///
  /// `matches` throws for failures other than a wrong key; let them propagate. Defaults to
  /// passing the result of `read()` to `matches`.
  func readFirstMatchingKey(
    backupSharePairIds: [String],
    matches: (String) async throws -> Bool
  ) async throws -> String?

  /// Copies the key labelled with `backupSharePairIds` to the single unlabelled key that SDK
  /// versions without labelled keys read. Called only once Portal lists those pairs as the
  /// active backup. Defaults to doing nothing.
  func promoteBackupKey(backupSharePairIds: [String]) async throws

  /// Deletes the keys labelled with `backupSharePairIds`. Called only once Portal reports that
  /// those pairs no longer exist. Never deletes an unlabelled key. Defaults to doing nothing.
  func deleteBackupKeys(backupSharePairIds: [String]) async throws
}

public extension PortalStorage {
  func decrypt(_ value: String, withKey: String) async throws -> String {
    return try await encryption.decrypt(value, withPrivateKey: withKey)
  }

  func encrypt(_ value: String) async throws -> EncryptData {
    return try await encryption.encrypt(value)
  }

  func write(_ value: String, backupSharePairIds _: [String]) async throws -> Bool {
    return try await write(value)
  }

  func readFirstMatchingKey(
    backupSharePairIds _: [String],
    matches: (String) async throws -> Bool
  ) async throws -> String? {
    let key = try await read()
    return try await matches(key) ? key : nil
  }

  func promoteBackupKey(backupSharePairIds _: [String]) async throws {}

  func deleteBackupKeys(backupSharePairIds _: [String]) async throws {}
}
