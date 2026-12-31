//
//  GDriveStorage.swift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import CommonCrypto
import Foundation

import GoogleSignIn

public class GDriveStorage: Storage, PortalStorage {
  public var accessToken: String?
  public weak var api: PortalApiProtocol?
  public var clientId: String? {
    get { return self.drive.clientId }
    set(clientId) { self.drive.clientId = clientId }
  }

  public let encryption: PortalEncryptionProtocol
  public var mobile: Mobile?
  public var folder: String {
    get { return self.drive.folder }
    set(folder) { self.drive.folder = folder }
  }

  var backupOption: GDriveBackupOption {
    get { return self.drive.backupOption ?? .appDataFolder }
    set(backupOption) { self.drive.backupOption = backupOption }
  }

  public var view: UIViewController? {
    get {
      return self.drive.view
    }
    set(view) {
      self.drive.view = view
    }
  }

  private var drive: GDriveClientProtocol
  private var filename: String?
  private var logger = PortalLogger.shared
  private var separator: String = ""
  private var filenameHashes: [String: String]?

  public init(
    mobile: Mobile? = nil,
    clientID: String? = nil,
    viewController: UIViewController? = nil,
    encryption: PortalEncryptionProtocol? = nil,
    driveClient: GDriveClientProtocol? = nil
  ) {
    self.mobile = mobile
    self.drive = driveClient ?? GDriveClient(clientId: clientID, view: viewController)
    self.encryption = encryption ?? PortalEncryption()
  }

  /*******************************************
   * Public functions
   *******************************************/

  /// Deletes the newest backup file of the first filename variant that has one.
  ///
  /// A client can hold several backup files (see `read()`); earlier files are not deleted.
  public func delete() async throws -> Bool {
    let hashes = try await getFilenameHashes()
    let useAppDataFolder = backupOption.usesAppDataFolder

    // One up-front token fetch so a missing or declined consent fails the whole
    // delete once, instead of re-presenting the prompt for every hash below.
    guard let accessToken = try? await drive.getAccessToken(), !accessToken.isEmpty else {
      throw GDriveStorageError.unableToDeleteFile
    }

    for hash in hashes.values {
      // The pre-flight cannot see a token that only Drive knows is revoked. If
      // the recovery sign-in triggered by that 401 is declined, fail here so the
      // remaining hashes do not each present the sheet again.
      let fileId: String
      do {
        fileId = try await drive.getIdForFilename(hash, useAppDataFolder: useAppDataFolder)
      } catch GDriveClientError.userNotAuthenticated {
        throw GDriveStorageError.unableToDeleteFile
      } catch {
        // Most hashes belong to other platforms and legitimately have no file
        // in this folder; log so a real failure on one of them stays visible.
        self.logger.debug("GDriveStorage.delete() - Skipping hash \(hash): \(error)")
        continue
      }

      do {
        if try await self.drive.delete(fileId) {
          return true
        }
      } catch GDriveClientError.userNotAuthenticated {
        throw GDriveStorageError.unableToDeleteFile
      }
    }

    throw GDriveStorageError.unableToDeleteFile
  }

  /// Reads the newest backup file of each filename variant, preferring the `default` one.
  ///
  /// A client can hold several backup files: a re-backup uploads its file next to the previous
  /// one, and Portal keeps the previous backup active until the new one completes. Recovery uses
  /// `readFirstMatchingKey`, which tries every file.
  public func read() async throws -> String {
    let hashes = try await getFilenameHashes()

    do {
      var recoveredFiles: [String: String] = [:]
      let shouldUseAppDataFolder: Bool = backupOption.usesAppDataFolder

      do {
        recoveredFiles = try await drive.recoverFiles(for: hashes, useAppDataFolder: shouldUseAppDataFolder)
      } catch GDriveClientError.userNotAuthenticated {
        // An authentication failure applies to both Drive spaces equally, so
        // the folder fallback below cannot succeed — it would only re-present
        // the consent prompt the user just declined.
        throw GDriveClientError.userNotAuthenticated
      } catch let GDriveClientError.authenticationNotInitialized(message) {
        throw GDriveClientError.authenticationNotInitialized(message)
      } catch {
        let shouldFallbackToGDrive: Bool = backupOption == .appDataFolderWithFallback
        if shouldFallbackToGDrive {
          recoveredFiles = try await drive.recoverFiles(for: hashes, useAppDataFolder: false)
        } else {
          throw error
        }
      }

      // Prioritize default file if available
      if let defaultFile = recoveredFiles["default"] {
        return defaultFile
      }

      // If iOS file is not available, return content of any recovered file
      if let anyContent = recoveredFiles.values.first {
        return anyContent
      }

      // This should never happen because recoverFiles throws an error if no files are recovered
      throw GDriveStorageError.unableToReadFile
    } catch let GDriveClientError.unableToRecoverAnyFiles(errors) {
      self.logger.error("GDriveStorage.read() - Unable to recover any files. Errors: \(errors)")
      throw GDriveStorageError.unableToReadFile
    } catch {
      self.logger.error("GDriveStorage.read() - Unexpected error: \(error)")
      throw GDriveStorageError.unableToReadFile
    }
  }

  public func write(_ value: String) async throws -> Bool {
    let filename = try await getDefaultFilename()
    return try await self.drive.write(filename, withContent: value)
  }

  /// Tries every backup file this client may have written and returns the first key `matches`
  /// accepts, or nil when files hold keys but none is accepted.
  ///
  /// A re-backup uploads its file next to the previous backup's, and the previous backup stays
  /// the active one until the new one completes, so the newest file is not always the right one.
  /// Candidates are tried one at a time: the app data folder first, then, with
  /// `.appDataFolderWithFallback`, the user folder; within a space every filename variant
  /// (`default` first) and every file with that name, newest first. Read-only: nothing is moved
  /// or deleted.
  ///
  /// Google Drive failures throw `GDriveStorageError.unableToReadFile`, as `read()` does, and so
  /// does a failure to list the app data folder when no key from the user folder is accepted:
  /// that key may be in the folder that could not be listed. Errors thrown by `matches`
  /// propagate unchanged, and a cancelled read throws the cancellation.
  public func readFirstMatchingKey(
    backupSharePairIds _: [String],
    matches: (String) async throws -> Bool
  ) async throws -> String? {
    var triedFileIds = Set<String>()
    var triedKeys = Set<String>()
    var appDataListingError: Error?

    // Configuration errors (no API, no binary, no client) are not Google Drive failures.
    let filenames = try await getCandidateFilenames()

    do {
      // One up-front token fetch so a missing or declined consent fails the whole read once,
      // instead of re-presenting the prompt for every file below.
      let accessToken = try await drive.getAccessToken()
      if accessToken.isEmpty {
        throw GDriveClientError.userNotAuthenticated
      }

      let spaces = backupOption == .appDataFolderWithFallback ? [true, false] : [backupOption.usesAppDataFolder]

      for useAppDataFolder in spaces {
        for filename in filenames {
          try Task.checkCancellation()

          let fileIds: [String]
          do {
            fileIds = try await drive.listFileIds(named: filename, useAppDataFolder: useAppDataFolder)
          } catch {
            // A cancelled read stops here instead of moving on to the next folder.
            try Self.rethrowIfCancelled(error)
            // Keep today's fallback: a failure in the app data folder moves on, to the remaining
            // filenames and then the user folder. Authentication failures apply to both spaces,
            // so they end the read.
            guard useAppDataFolder, backupOption == .appDataFolderWithFallback, !Self.isAuthenticationFailure(error) else {
              throw error
            }
            self.logger.info("GDriveStorage.readFirstMatchingKey() - Listing the app data folder failed, moving on: \(error)")
            appDataListingError = appDataListingError ?? error
            continue
          }

          for fileId in fileIds where triedFileIds.insert(fileId).inserted {
            try Task.checkCancellation()

            let content: String
            do {
              content = try await drive.read(fileId).trimmingCharacters(in: .whitespacesAndNewlines)
            } catch let error as PortalRequestsError where error.httpStatusCode == 404 {
              // Deleted since it was listed, for example by an earlier SDK version's backup.
              self.logger.info("GDriveStorage.readFirstMatchingKey() - Skipping file \(fileId): it no longer exists.")
              continue
            }
            guard BackupSharePairs.isBackupKeyCandidate(content) else {
              self.logger.info("GDriveStorage.readFirstMatchingKey() - Skipping file \(fileId): it does not contain a backup key.")
              continue
            }
            guard triedKeys.insert(content).inserted else {
              continue
            }

            let isMatch: Bool
            do {
              isMatch = try await matches(content)
            } catch {
              throw MatcherFailure(underlying: error)
            }
            if isMatch {
              return content
            }
          }
        }
      }
    } catch let failure as MatcherFailure {
      throw failure.underlying
    } catch {
      // A cancellation is not a Google Drive failure.
      try Self.rethrowIfCancelled(error)
      self.logger.error("GDriveStorage.readFirstMatchingKey() - Unable to read the backup files: \(error)")
      throw GDriveStorageError.unableToReadFile
    }

    if let appDataListingError {
      self.logger.error("GDriveStorage.readFirstMatchingKey() - No accepted key, and the app data folder could not be listed: \(appDataListingError)")
      throw GDriveStorageError.unableToReadFile
    }
    if triedFileIds.isEmpty {
      self.logger.error("GDriveStorage.readFirstMatchingKey() - No backup file found.")
      throw GDriveStorageError.unableToReadFile
    }
    if triedKeys.isEmpty {
      self.logger.error("GDriveStorage.readFirstMatchingKey() - No backup file contains a backup key.")
      throw GDriveStorageError.unableToReadFile
    }

    return nil
  }

  /// Carries an error thrown by a `readFirstMatchingKey` matcher past the Google Drive error mapping.
  private struct MatcherFailure: Error {
    let underlying: Error
  }

  /// Runs the interactive Google sign-in, requesting the Drive scopes required
  /// by the configured backup option in the sign-in sheet itself. Returns only
  /// after the user has answered the consent prompt and every required scope
  /// was granted; throws `GoogleAuthError.scopesNotGranted(missing:)` when the
  /// user declines a required scope.
  public func signIn() async throws -> GIDGoogleUser {
    guard let auth = drive.auth else {
      self.logger.debug("GDriveStorage.signIn() - ❌ Authentication not initialized. GDrive config has not been set yet.")
      throw GDriveClientError.authenticationNotInitialized("Please call Portal.setGDriveConfiguration() to configure GoogleDrive")
    }

    return try await auth.signIn()
  }

  /// Clears the stored Google session so the next Drive operation runs a fresh
  /// interactive sign-in. Use this to recover from a revoked or expired Google
  /// grant, or to let the user switch Google accounts. Requires only
  /// `setGDriveConfiguration`; no presenting view is needed to sign out.
  public func signOut() throws {
    guard drive.clientId != nil else {
      self.logger.debug("GDriveStorage.signOut() - ❌ GDrive config has not been set yet.")
      throw GDriveClientError.authenticationNotInitialized("Please call Portal.setGDriveConfiguration() to configure GoogleDrive")
    }

    if let auth = drive.auth {
      auth.signOut()
    } else {
      // Configured, but no presenting view has been set yet so no GoogleAuth
      // wrapper exists; clearing the stored session needs no view.
      GIDSignIn.sharedInstance.signOut()
    }
  }

  public func validateOperations() async throws -> Bool {
    return try await self.drive.validateOperations()
  }

  /*******************************************
   * Private functions
   *******************************************/
  private func getFilenameHashes() async throws -> [String: String] {
    guard let api = self.api else {
      throw GDriveStorageError.portalApiNotConfigured
    }

    guard let client = try await api.client else {
      throw GDriveStorageError.unableToGetClient
    }

    let custodianId = client.custodian.id
    let clientId = client.id
    self.filenameHashes = try await self.fetchFileHashes(custodianId: custodianId, clientId: clientId)

    return self.filenameHashes!
  }

  private func getDefaultFilename() async throws -> String {
    let hashes = try await getFilenameHashes()
    guard let defaultHash = hashes["default"] else {
      throw GDriveStorageError.unableToFetchDefaultHash
    }
    return defaultHash
  }

  /// Every filename variant a Portal SDK may have written for this client, `default` first, then
  /// the platform variants in a fixed order, without duplicates.
  private func getCandidateFilenames() async throws -> [String] {
    let hashes = try await getFilenameHashes()
    var seen = Set<String>()
    let ordered = [hashes["default"]] + hashes.keys.sorted().filter { $0 != "default" }.map { hashes[$0] }

    return ordered.compactMap { $0 }.filter { seen.insert($0).inserted }
  }

  /// Rethrows a cancellation unchanged (`CancellationError`, `URLError(.cancelled)`), and any
  /// failure of a cancelled task as `CancellationError`, so it is not reported as a Drive failure.
  private static func rethrowIfCancelled(_ error: Error) throws {
    if error is CancellationError || (error as? URLError)?.code == .cancelled {
      throw error
    }
    if Task.isCancelled {
      throw CancellationError()
    }
  }

  private static func isAuthenticationFailure(_ error: Error) -> Bool {
    switch error as? GDriveClientError {
    case .userNotAuthenticated, .authenticationNotInitialized:
      return true
    default:
      return false
    }
  }

  private func fetchFileHashes(custodianId: String, clientId: String) async throws -> [String: String] {
    let input = [
      "custodianId": custodianId,
      "clientId": clientId
    ]

    guard let mobile = self.mobile else {
      throw GDriveStorageError.binaryNotConfigured
    }

    guard let inputJSON = try? JSONSerialization.data(withJSONObject: input),
          let inputJSONString = String(data: inputJSON, encoding: .utf8)
    else {
      throw GDriveStorageError.unableToFetchClientData
    }

    let hashesJSON = mobile.MobileGetCustodianIdClientIdHashes(inputJSONString)

    guard let hashesData = hashesJSON.data(using: .utf8) else {
      throw GDriveStorageError.unableToFetchClientData
    }

    do {
      let response = try JSONDecoder().decode(CustodianIDClientIDHashesResponse.self, from: hashesData)

      if let error = response.error {
        self.logger.error("GDriveStorage.fetchFileHashes() - \(String(describing: error.message))")
        throw GDriveStorageError.unableToFetchClientData
      }

      guard let hashes = response.data else {
        throw GDriveStorageError.unableToFetchClientData
      }

      return hashes.toMap()
    } catch {
      if let decodingError = error as? DecodingError {
        self.logger.error("GDriveStorage.fetchFileHashes() - Decoding Error: \(decodingError)")
      }
      throw GDriveStorageError.unableToFetchClientData
    }
  }
}

struct CustodianIDClientIDHashesResponse: Codable {
  let data: CustodianIDClientIDHashes?
  let error: PortalError?
}

struct CustodianIDClientIDHashes: Codable {
  let android, defaultHash, ios, reactNative, webSDK: String

  enum CodingKeys: String, CodingKey {
    case android
    case defaultHash = "default"
    case ios
    case reactNative = "react_native"
    case webSDK = "web_sdk"
  }

  func toMap() -> [String: String] {
    return [
      "android": self.android,
      "default": self.defaultHash,
      "ios": self.ios,
      "react_native": self.reactNative,
      "web_sdk": self.webSDK
    ]
  }
}

public enum GDriveStorageError: LocalizedError, Equatable {
  case portalApiNotConfigured
  case binaryNotConfigured
  case unableToFetchClientData
  case unableToGetClient
  case unableToDeleteFile
  case unableToReadFile
  case unableToFetchDefaultHash
  case unknownError
}
