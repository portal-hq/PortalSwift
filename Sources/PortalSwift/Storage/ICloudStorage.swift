//
//  ICloudStorage.swift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import CommonCrypto
import Foundation

/// A storage class that uses iCloud's key-value store to store/retrieve private keys.
public class ICloudStorage: Storage, PortalStorage {
  public enum ICloudStorageError: LocalizedError {
    case noAPIKeyProvided(String)
    case noAccessToICloud(String)
    case notSignedIntoICloud(String)
    case unableToDeriveKey(String)
    case unableToRetrieveClient(String)
    case failedValidateOperations(String)
    case binaryNotConfigured
    case unableToFetchClientData
    case unableToDeleteFile
    case unableToReadFile
    case unableToFetchIOSHash
    case unknownError
  }

  public enum ICloudStatus: String {
    case available
    case notSignedIn
    case noAccess
  }

  public var mobile: Mobile?
  /// The Portal API instance to retrieve the client's and custodian's IDs.
  public weak var api: PortalApiProtocol?
  /// The key used to store the private key in iCloud.
  public var key: String = ""

  public let encryption: PortalEncryptionProtocol

  private let logger = PortalLogger.shared
  private let storage: PortalKeyValueStoreProtocol
  /// The key hashes of the client they were computed for, so a different signed-in client
  /// never reuses them.
  private var filenameHashes: (clientId: String, hashes: [String: String])?

  /// `NSUbiquitousKeyValueStore` rejects keys longer than 64 bytes (UTF-8).
  private static let maxKeyBytes = 64

  public init(
    mobile: Mobile? = nil,
    encryption: PortalEncryptionProtocol? = nil,
    keyValueStore: PortalKeyValueStoreProtocol? = nil
  ) {
    self.encryption = encryption ?? PortalEncryption()
    self.storage = keyValueStore ?? PortalKeyValueStore()
    self.mobile = mobile
  }

  /*******************************************
   * Public functions
   *******************************************/

  public func delete() async throws -> Bool {
    let hashes = try await getFilenameHashes()

    for hash in hashes.values {
      if self.storage.delete(hash) {
        return true
      }
    }

    throw ICloudStorageError.unableToDeleteFile
  }

  public func read() async throws -> String {
    let hashes = try await getFilenameHashes()

    for hash in hashes.values {
      let value = self.storage.read(hash)
      if !value.isEmpty {
        return value
      }
    }

    throw ICloudStorageError.unableToReadFile
  }

  public func write(_ value: String) async throws -> Bool {
    let key = try await getDefaultFilename()
    return self.storage.write(key, value: value)
  }

  /// Stores the key of a backup under one key per backup share pair, `<default hash>.<pair id>`,
  /// so a new backup never overwrites the key of the backup that is still active. The key that
  /// SDK versions without labelled keys read is left as it is until the backup completes (see
  /// `promoteBackupKey`). Throws `unableToDeriveKey` without writing when `backupSharePairIds` is
  /// empty, rather than replacing that key: use `write(_:)` to write it.
  public func write(_ value: String, backupSharePairIds: [String]) async throws -> Bool {
    guard !backupSharePairIds.isEmpty else {
      throw ICloudStorageError.unableToDeriveKey("A backup key is written under the backup share pair IDs of its backup, and none was given.")
    }

    for key in try await getPairScopedKeys(backupSharePairIds) {
      _ = self.storage.write(key, value: value)
      guard self.storage.read(key) == value else {
        throw ICloudStorageError.failedValidateOperations("Failed to verify the backup key written to iCloud under \(key).")
      }
    }

    return true
  }

  /// Tries the keys stored for `backupSharePairIds` (the active backup) first, then the key
  /// written before backups were stored per pair.
  public func readFirstMatchingKey(
    backupSharePairIds: [String],
    matches: (String) async throws -> Bool
  ) async throws -> String? {
    let hashes = try await getFilenameHashes()
    let pairScopedKeys = backupSharePairIds.compactMap { pairScopedKey($0, hashes: hashes) }
    var seenKeys = Set<String>()
    let candidateKeys = (pairScopedKeys + Self.legacyKeys(hashes)).filter { seenKeys.insert($0).inserted }

    var triedValues = Set<String>()
    for key in candidateKeys {
      let value = self.storage.read(key).trimmingCharacters(in: .whitespacesAndNewlines)
      if value.isEmpty {
        continue
      }
      guard BackupSharePairs.isBackupKeyCandidate(value) else {
        self.logger.info("ICloudStorage.readFirstMatchingKey() - Skipping \(key): it does not contain a backup key.")
        continue
      }
      guard triedValues.insert(value).inserted else {
        continue
      }

      if try await matches(value) {
        return value
      }
    }

    if triedValues.isEmpty {
      throw ICloudStorageError.unableToReadFile
    }

    return nil
  }

  /// SDK versions without labelled keys read only the unlabelled key, so it is overwritten with
  /// the new backup's key only once Portal lists that backup as the active one. Every legacy key
  /// that already holds a value is updated, since older SDK versions read whichever they find.
  public func promoteBackupKey(backupSharePairIds: [String]) async throws {
    let values = try Set(await getPairScopedKeys(backupSharePairIds).map { self.storage.read($0) })
    guard values.count == 1, let value = values.first, BackupSharePairs.isBackupKeyCandidate(value) else {
      throw ICloudStorageError.unableToReadFile
    }

    let hashes = try await getFilenameHashes()
    let legacyKeys = Self.legacyKeys(hashes).enumerated().filter { index, key in
      // The default key is the one this SDK writes; the others only if an older SDK wrote them.
      index == 0 || !self.storage.read(key).isEmpty
    }.map(\.element)

    for key in legacyKeys where self.storage.read(key) != value {
      _ = self.storage.write(key, value: value)
      guard self.storage.read(key) == value else {
        throw ICloudStorageError.failedValidateOperations("Failed to verify the backup key copied to \(key).")
      }
    }
  }

  /// Deletes the keys stored for `backupSharePairIds`. Never deletes an unlabelled key.
  public func deleteBackupKeys(backupSharePairIds: [String]) async throws {
    for key in try await getPairScopedKeys(backupSharePairIds) {
      _ = self.storage.delete(key)
    }
  }

  public func validateOperations() async throws -> Bool {
    let testKey = "portal_test"
    let testValue = "test_value"

    _ = self.storage.write(testKey, value: testValue)

    let readValue = self.storage.read(testKey)
    if readValue == testValue {
      _ = self.storage.delete(testKey)
      return true
    } else {
      throw ICloudStorageError.failedValidateOperations("Failed to read/write test data")
    }
  }

  /****************************
   * Private functions
   *******************************************/

  private func getFilenameHashes() async throws -> [String: String] {
    guard let api = self.api else {
      throw ICloudStorageError.noAPIKeyProvided("No API key provided")
    }

    guard let client = try await api.client else {
      throw ICloudStorageError.unableToRetrieveClient("Unable to retrieve client from PortalApi.")
    }

    if let cached = self.filenameHashes, cached.clientId == client.id {
      return cached.hashes
    }

    let hashes = try await self.fetchFileHashes(custodianId: client.custodian.id, clientId: client.id)
    self.filenameHashes = (clientId: client.id, hashes: hashes)

    return hashes
  }

  /// The key of one backup share pair, or nil when it would exceed the key-value store's limit.
  private func pairScopedKey(_ backupSharePairId: String, hashes: [String: String]) -> String? {
    guard let defaultHash = hashes["default"], !backupSharePairId.isEmpty else {
      return nil
    }
    let key = "\(defaultHash).\(backupSharePairId)"
    return key.utf8.count <= Self.maxKeyBytes ? key : nil
  }

  private func getPairScopedKeys(_ backupSharePairIds: [String]) async throws -> [String] {
    let hashes = try await getFilenameHashes()

    return try backupSharePairIds.map { backupSharePairId in
      guard let key = pairScopedKey(backupSharePairId, hashes: hashes) else {
        throw ICloudStorageError.unableToDeriveKey("Unable to derive an iCloud key of at most \(Self.maxKeyBytes) bytes for backup share pair \(backupSharePairId).")
      }
      return key
    }
  }

  /// The unlabelled keys SDK versions without labelled keys wrote: `default` first, then the
  /// platform variants in a fixed order, without duplicates.
  private static func legacyKeys(_ hashes: [String: String]) -> [String] {
    var seen = Set<String>()
    let ordered = [hashes["default"]] + hashes.keys.sorted().filter { $0 != "default" }.map { hashes[$0] }

    return ordered.compactMap { $0 }.filter { seen.insert($0).inserted }
  }

  private func getDefaultFilename() async throws -> String {
    let hashes = try await getFilenameHashes()
    guard let defaultHash = hashes["default"] else {
      throw ICloudStorageError.unableToFetchIOSHash
    }
    return defaultHash
  }

  private func fetchFileHashes(custodianId: String, clientId: String) async throws -> [String: String] {
    let input = [
      "custodianId": custodianId,
      "clientId": clientId
    ]

    guard let mobile = self.mobile else {
      throw ICloudStorageError.binaryNotConfigured
    }

    guard let inputJSON = try? JSONSerialization.data(withJSONObject: input),
          let inputJSONString = String(data: inputJSON, encoding: .utf8)
    else {
      throw ICloudStorageError.unableToFetchClientData
    }

    let hashesJSON = mobile.MobileGetCustodianIdClientIdHashes(inputJSONString)

    guard let hashesData = hashesJSON.data(using: .utf8) else {
      throw ICloudStorageError.unableToFetchClientData
    }

    do {
      let response = try JSONDecoder().decode(CustodianIDClientIDHashesResponse.self, from: hashesData)

      if response.error != nil {
        throw ICloudStorageError.unableToFetchClientData
      }

      guard let hashes = response.data else {
        throw ICloudStorageError.unableToFetchClientData
      }

      return hashes.toMap()
    } catch {
      throw ICloudStorageError.unableToFetchClientData
    }
  }
}
