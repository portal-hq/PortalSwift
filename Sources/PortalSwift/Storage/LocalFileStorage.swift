//
//  LocalFileStorage.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import Foundation

public enum LocalFileStorageError: LocalizedError {
  case mustExtendStorageClass
  case fileNotFound
  case writeError
  case readError
}

public class LocalFileStorage: Storage, PortalStorage {
  public weak var api: PortalApiProtocol?
  public let encryption: PortalEncryptionProtocol
  var fileName: String = "PORTAL_BACKUP_SHARE"

  public init(fileName: String = "PORTAL_BACKUP_SHARE", encryption: PortalEncryptionProtocol = PortalEncryption()) {
    self.encryption = encryption
    self.fileName = fileName
    super.init()
  }

  /*******************************************
   * Public functions
   *******************************************/

  /// Deletes an item in storage.
  public func delete() async throws -> Bool {
    let fileURL = self.getDocumentsDirectory().appendingPathComponent(self.fileName)

    do {
      try FileManager.default.removeItem(at: fileURL)
      return true
    } catch {
      throw LocalFileStorageError.fileNotFound
    }
  }

  /// Reads an item from storage.
  public func read() async throws -> String {
    let fileURL = self.getDocumentsDirectory().appendingPathComponent(self.fileName)

    do {
      let content = try String(contentsOf: fileURL)
      return content
    } catch {
      throw LocalFileStorageError.readError
    }
  }

  public func validateOperations() async throws -> Bool {
    return true
  }

  /// Writes an item to storage.
  public func write(_ value: String) async throws -> Bool {
    let fileURL = self.getDocumentsDirectory().appendingPathComponent(self.fileName)

    do {
      try value.write(to: fileURL, atomically: true, encoding: .utf8)

      return true
    } catch {
      throw LocalFileStorageError.writeError
    }
  }

  /// Stores the key of a backup in one file per backup share pair, `<fileName>.<pair id>`, so a
  /// new backup never overwrites the key of the backup that is still active. The original file,
  /// which SDK versions without labelled keys read, is left as it is until the backup completes
  /// (see `promoteBackupKey`). Throws `writeError` without writing when `backupSharePairIds` is
  /// empty, rather than replacing that file: use `write(_:)` to write it.
  public func write(_ value: String, backupSharePairIds: [String]) async throws -> Bool {
    guard !backupSharePairIds.isEmpty else {
      throw LocalFileStorageError.writeError
    }

    for fileURL in try self.pairScopedFileURLs(backupSharePairIds) {
      do {
        try value.write(to: fileURL, atomically: true, encoding: .utf8)
      } catch {
        throw LocalFileStorageError.writeError
      }
    }

    return true
  }

  /// Tries the files stored for `backupSharePairIds` (the active backup) first, then the file
  /// written before backups were stored per pair.
  public func readFirstMatchingKey(
    backupSharePairIds: [String],
    matches: (String) async throws -> Bool
  ) async throws -> String? {
    // A pair id that cannot name a file has no file to read; the others are still tried.
    let candidateURLs = backupSharePairIds.compactMap { try? self.pairScopedFileURLs([$0]).first }
    var triedValues = Set<String>()

    for fileURL in candidateURLs + [self.fileURL(self.fileName)] {
      // Only a missing file means "no key here". Any other read failure, such as a file the
      // locked device cannot open yet, must not fall through to an older backup's key.
      guard FileManager.default.fileExists(atPath: fileURL.path) else {
        continue
      }
      let content: String
      do {
        content = try String(contentsOf: fileURL)
      } catch {
        throw LocalFileStorageError.readError
      }
      let value = content.trimmingCharacters(in: .whitespacesAndNewlines)
      guard BackupSharePairs.isBackupKeyCandidate(value), triedValues.insert(value).inserted else {
        continue
      }

      if try await matches(value) {
        return value
      }
    }

    if triedValues.isEmpty {
      throw LocalFileStorageError.readError
    }

    return nil
  }

  /// Copies the new backup's key to the original file, which SDK versions without labelled keys
  /// read, once Portal lists that backup as the active one.
  public func promoteBackupKey(backupSharePairIds: [String]) async throws {
    let values = try Set(self.pairScopedFileURLs(backupSharePairIds).map { try? String(contentsOf: $0) })
    guard values.count == 1, let value = values.first ?? nil, BackupSharePairs.isBackupKeyCandidate(value) else {
      throw LocalFileStorageError.readError
    }

    do {
      try value.write(to: self.fileURL(self.fileName), atomically: true, encoding: .utf8)
    } catch {
      throw LocalFileStorageError.writeError
    }
  }

  /// Deletes the files stored for `backupSharePairIds`. Never deletes the original file.
  public func deleteBackupKeys(backupSharePairIds: [String]) async throws {
    for fileURL in try self.pairScopedFileURLs(backupSharePairIds) {
      try? FileManager.default.removeItem(at: fileURL)
    }
  }

  /*******************************************
   * Private functions
   *******************************************/

  private func fileURL(_ name: String) -> URL {
    self.getDocumentsDirectory().appendingPathComponent(name)
  }

  /// Pair ids are generated by Portal; anything other than a plain identifier is rejected so it
  /// can never name a file outside the documents directory.
  private func pairScopedFileURLs(_ backupSharePairIds: [String]) throws -> [URL] {
    try backupSharePairIds.map { backupSharePairId in
      let isPlainIdentifier = !backupSharePairId.isEmpty && backupSharePairId.unicodeScalars.allSatisfy { scalar in
        (scalar.isASCII && CharacterSet.alphanumerics.contains(scalar)) || scalar == "-" || scalar == "_"
      }
      guard isPlainIdentifier else {
        throw LocalFileStorageError.writeError
      }
      return self.fileURL("\(self.fileName).\(backupSharePairId)")
    }
  }

  /// Get the documents directory for the app.
  private func getDocumentsDirectory() -> URL {
    let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
    return paths[0]
  }

  /*******************************************
   * Deprecated functions
   *******************************************/

  /// Deletes an item in storage.
  override public func delete(completion: @escaping (Result<Bool>) -> Void) {
    let fileURL = self.getDocumentsDirectory().appendingPathComponent(self.fileName)

    do {
      try FileManager.default.removeItem(at: fileURL)
      completion(Result(data: true))
    } catch {
      completion(Result(error: LocalFileStorageError.fileNotFound))
    }
  }

  /// Reads an item from storage.
  override public func read(completion: @escaping (Result<String>) -> Void) {
    let fileURL = self.getDocumentsDirectory().appendingPathComponent(self.fileName)

    do {
      let content = try String(contentsOf: fileURL)
      completion(Result(data: content))
    } catch {
      completion(Result(error: LocalFileStorageError.readError))
    }
  }

  /// Writes an item to storage.
  override public func write(privateKey content: String, completion: @escaping (Result<Bool>) -> Void) {
    let fileURL = self.getDocumentsDirectory().appendingPathComponent(self.fileName)

    do {
      try content.write(to: fileURL, atomically: true, encoding: .utf8)
      completion(Result(data: true))
    } catch {
      completion(Result(error: LocalFileStorageError.writeError))
    }
  }
}
