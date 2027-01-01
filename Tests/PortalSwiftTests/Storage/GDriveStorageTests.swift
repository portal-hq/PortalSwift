//
//  GDriveStorageTests.swift
//  PortalSwift_Tests
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import GoogleSignIn
@testable import PortalSwift
import XCTest

final class GDriveStorageTests: XCTestCase {
  var storage: GDriveStorage? = nil
  var portalApi: PortalApiProtocol? = nil

  override func setUpWithError() throws {
    initGDriveStorage()
  }

  override func tearDownWithError() throws {
    storage = nil
  }

  func testDecrypt() async throws {
    let expectation = XCTestExpectation(description: "PasswordStorage.write(value)")
    let mockGenerateResponse = try MockConstants.mockGenerateResponse
    let decryptResult = try await storage?.decrypt(MockConstants.mockCiphertext, withKey: MockConstants.mockEncryptionKey)
    guard let decryptedData = decryptResult?.data(using: .utf8) else {
      throw PasswordStorageError.unableToEncodeData
    }
    let generateResponse = try JSONDecoder().decode(PortalMpcGenerateResponse.self, from: decryptedData)
    XCTAssertEqual(generateResponse["ED25519"]?.id, mockGenerateResponse["ED25519"]?.id)
    XCTAssertEqual(generateResponse["SECP256K1"]?.id, mockGenerateResponse["SECP256K1"]?.id)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func testEncrypt() async throws {
    let expectation = XCTestExpectation(description: "GDriveStorage.write(value)")
    let shareData = try JSONEncoder().encode(MockConstants.mockWalletSigningShare)
    guard let shareString = String(data: shareData, encoding: .utf8) else {
      throw PasswordStorageError.unableToEncodeData
    }
    let encryptedData = try await storage?.encrypt(shareString)
    XCTAssertEqual(encryptedData, MockConstants.mockEncryptData)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func testValidateOperations() async throws {}
}

// MARK: - test helpers

extension GDriveStorageTests {
  func initGDriveStorage(
    mobile: Mobile? = nil,
    encryption: PortalEncryptionProtocol? = nil,
    driveClient: GDriveClientProtocol? = nil,
    portalRequests: PortalRequestsProtocol? = nil
  ) {
    let mobileSpy = mobile ?? MobileSpy()
    let encryptionObj = encryption ?? MockPortalEncryption()
    let clientId = driveClient ?? MockGDriveClient()
    let requests = portalRequests ?? MockPortalRequests()
    storage = GDriveStorage(mobile: mobileSpy, encryption: encryptionObj, driveClient: clientId)
    portalApi = PortalApi(apiKey: MockConstants.mockApiKey, requests: requests)
    storage?.api = portalApi
  }
}

// MARK: - delete test

extension GDriveStorageTests {
  func testDelete() async throws {
    let expectation = XCTestExpectation(description: "GDriveStorage.write(value)")
    let success = try await storage?.delete() ?? false
    XCTAssertTrue(success)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func test_delete_willCall_driveGetIdForFilename_onlyOnce() async throws {
    // given
    let driveClient = GDriveClientSpy()
    initGDriveStorage(driveClient: driveClient)

    // and given
    _ = try await storage?.delete()

    // then
    XCTAssertEqual(driveClient.getIdForFilenameCallsCount, 1)
  }

  func test_delete_willThrowCorrectError_whenAccessTokenIsEmpty() async throws {
    // given
    let driveClient = GDriveClientSpy()
    driveClient.getAccessTokenReturnValue = ""
    initGDriveStorage(driveClient: driveClient)

    do {
      // and given
      _ = try await storage?.delete()
      XCTFail("Expected error not thrown when calling GDriveStorage.delete() with an empty access token.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, GDriveStorageError.unableToDeleteFile)
      XCTAssertEqual(driveClient.getIdForFilenameCallsCount, 0)
      XCTAssertEqual(driveClient.deleteCallsCount, 0)
    }
  }

  func test_delete_willFailOnce_whenRecoverySignInIsDeclinedMidLoop() async throws {
    // given the pre-flight passes (cached token) but Drive rejects it and the
    // user declines the recovery sign-in inside the loop
    let driveClient = GDriveClientSpy()
    driveClient.getIdForFilenameThrowableError = GDriveClientError.userNotAuthenticated
    initGDriveStorage(driveClient: driveClient)

    do {
      // and given
      _ = try await storage?.delete()
      XCTFail("Expected error not thrown when calling GDriveStorage.delete() after the recovery sign-in was declined.")
    } catch {
      // then the remaining hashes must not each re-present the sign-in sheet
      XCTAssertEqual(error as? GDriveStorageError, GDriveStorageError.unableToDeleteFile)
      XCTAssertEqual(driveClient.getIdForFilenameCallsCount, 1)
      XCTAssertEqual(driveClient.deleteCallsCount, 0)
    }
  }

  func test_delete_willThrowCorrectError_whenGetAccessTokenThrows() async throws {
    // given
    let driveClient = GDriveClientSpy()
    driveClient.getAccessTokenThrowableError = GDriveClientError.userNotAuthenticated
    initGDriveStorage(driveClient: driveClient)

    do {
      // and given
      _ = try await storage?.delete()
      XCTFail("Expected error not thrown when calling GDriveStorage.delete() when fetching the access token fails.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, GDriveStorageError.unableToDeleteFile)
      XCTAssertEqual(driveClient.getIdForFilenameCallsCount, 0)
      XCTAssertEqual(driveClient.deleteCallsCount, 0)
    }
  }

//  func test_delete_willCall_driveGetIdForFilename_passingCorrectFilename() async throws {
//    // given
//    let driveClient = GDriveClientSpy()
//    initGDriveStorage(driveClient: driveClient)
//    let filename = try await storage?.getFilename() ?? ""
//
//    // and given
//    _ = try await storage?.delete()
//
//    // then
//    XCTAssertEqual(driveClient.getIdForFilenameFilenameParam, filename)
//  }

  func test_delete_willCall_driveDelete_onlyOnce() async throws {
    // given
    let driveClient = GDriveClientSpy()
    initGDriveStorage(driveClient: driveClient)

    // and given
    _ = try await storage?.delete()

    // then
    XCTAssertEqual(driveClient.deleteCallsCount, 1)
  }

  func test_delete_willCall_driveDelete_passingCorrectFileId() async throws {
    // given
    let testId = "test-id"
    let driveClient = GDriveClientSpy()
    initGDriveStorage(driveClient: driveClient)
    driveClient.getIdForFilenameReturnValue = testId

    // and given
    _ = try await storage?.delete()

    // then
    XCTAssertEqual(driveClient.deleteKeyParam, testId)
  }
}

// MARK: - read test

extension GDriveStorageTests {
//  func testRead() async throws {
//    let expectation = XCTestExpectation(description: "GDriveStorage.write(value)")
//    let result = try await storage?.read()
//    XCTAssertEqual(result, MockConstants.mockEncryptionKey)
//    expectation.fulfill()
//    await fulfillment(of: [expectation], timeout: 5.0)
//  }
//
//  func test_read_willCall_driveGetIdForFilename_onlyOnce() async throws {
//    // given
//    let driveClient = GDriveClientSpy()
//    initGDriveStorage(driveClient: driveClient)
//
//    // and given
//    _ = try await storage?.read()
//
//    // then
//    XCTAssertEqual(driveClient.getIdForFilenameCallsCount, 1)
//  }

//  func test_read_willCall_driveGetIdForFilename_passingCorrectFilename() async throws {
//    // given
//    let driveClient = GDriveClientSpy()
//    initGDriveStorage(driveClient: driveClient)
//    let filename = try await storage?.getFilename() ?? ""
//
//    // and given
//    _ = try await storage?.read()
//
//    // then
//    XCTAssertEqual(driveClient.getIdForFilenameFilenameParam, filename)
//  }

  func test_read_willNotFallBackToGDriveFolder_whenUserIsNotAuthenticated() async throws {
    // given
    let driveClient = GDriveClientSpy()
    driveClient.recoverFilesThrowableError = GDriveClientError.userNotAuthenticated
    initGDriveStorage(driveClient: driveClient)
    storage?.backupOption = .appDataFolderWithFallback

    do {
      // and given
      _ = try await storage?.read()
      XCTFail("Expected error not thrown when calling GDriveStorage.read() while the user is not authenticated.")
    } catch {
      // then an authentication failure must not trigger the user-visible-folder
      // fallback, which would re-present the consent prompt the user declined
      XCTAssertEqual(error as? GDriveStorageError, GDriveStorageError.unableToReadFile)
      XCTAssertEqual(driveClient.recoverFilesCallsCount, 1)
    }
  }

  func test_read_willFallBackToGDriveFolder_whenRecoveryFailsForOtherReasons() async throws {
    // given
    let driveClient = GDriveClientSpy()
    driveClient.recoverFilesThrowableError = GDriveClientError.noFileFound
    initGDriveStorage(driveClient: driveClient)
    storage?.backupOption = .appDataFolderWithFallback

    do {
      // and given
      _ = try await storage?.read()
      XCTFail("Expected error not thrown when calling GDriveStorage.read() while recovery fails in both folders.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, GDriveStorageError.unableToReadFile)
      XCTAssertEqual(driveClient.recoverFilesCallsCount, 2)
      XCTAssertEqual(driveClient.recoverFilesUseAppDataFolderParam, false)
    }
  }

  func test_read_willCall_driveRecoverFiles_onlyOnce() async throws {
    // given
    let driveClient = GDriveClientSpy()
    initGDriveStorage(driveClient: driveClient)

    // and given
    _ = try await storage?.read()

    // then
    XCTAssertEqual(driveClient.recoverFilesCallsCount, 1)
  }

  func test_read_willCall_driveRecoverFiles_passingCorrectFileId() async throws {
    // given
    let recoverFiles = [
      "ios": "b04be2b5803a6aec128101a506baafb34a90d16bba8d30133c9f5bd21236ff82",
      "web_sdk": "347847577",
      "default": "347847577",
      "android": "347847577",
      "react_native": "347847577"
    ]

    let driveClient = GDriveClientSpy()
    initGDriveStorage(driveClient: driveClient)

    // and given
    _ = try await storage?.read()

    // then
    XCTAssertEqual(driveClient.recoverFilesHashesParam, recoverFiles)
  }
}

// MARK: - signIn test

extension GDriveStorageTests {
  func testSignIn() async throws {
    let expectation = XCTestExpectation(description: "GDriveStorage.write(value)")

    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func test_signIn_willThrowCorrectError_whenDriveAuthNotAvailable() async throws {
    // given
    let driveClient = GDriveClientSpy()
    driveClient.auth = nil
    initGDriveStorage(driveClient: driveClient)

    do {
      // and given
      _ = try await storage?.signIn()
      XCTFail("Expected error not thrown when calling GDriveStorage.signIn() when there is no GDriveClient.auth object.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveClientError, GDriveClientError.authenticationNotInitialized("Please call Portal.setGDriveConfiguration() to configure GoogleDrive"))
    }
  }
}

// MARK: - signOut test

private class SignOutCountingGoogleAuth: GoogleAuth {
  var signOutCallsCount = 0

  override func signOut() {
    signOutCallsCount += 1
  }
}

extension GDriveStorageTests {
  func test_signOut_willCallGoogleAuthSignOut() throws {
    // given a configured client with a live GoogleAuth wrapper
    let driveClient = GDriveClientSpy()
    driveClient.clientId = MockConstants.mockGDriveClientId
    let auth = SignOutCountingGoogleAuth(config: GIDConfiguration(clientID: MockConstants.mockGDriveClientId))
    driveClient.auth = auth
    initGDriveStorage(driveClient: driveClient)

    // and given
    try storage?.signOut()

    // then
    XCTAssertEqual(auth.signOutCallsCount, 1)
  }

  func test_signOut_willNotThrow_whenConfiguredWithoutView() throws {
    // given a configured client whose presenting view has not been set yet, so
    // no GoogleAuth wrapper exists
    let driveClient = GDriveClientSpy()
    driveClient.clientId = MockConstants.mockGDriveClientId
    driveClient.auth = nil
    initGDriveStorage(driveClient: driveClient)

    // then signing out needs no view
    XCTAssertNoThrow(try storage?.signOut())
  }

  func test_signOut_willThrowCorrectError_whenDriveIsNotConfigured() throws {
    // given
    let driveClient = GDriveClientSpy()
    driveClient.clientId = nil
    driveClient.auth = nil
    initGDriveStorage(driveClient: driveClient)

    do {
      // and given
      try storage?.signOut()
      XCTFail("Expected error not thrown when calling GDriveStorage.signOut() when there is no GDriveClient.auth object.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveClientError, GDriveClientError.authenticationNotInitialized("Please call Portal.setGDriveConfiguration() to configure GoogleDrive"))
    }
  }
}

// MARK: - validateOperations test

extension GDriveStorageTests {
  func test_validateOperations_willCall_driveValidateOperations_onlyOnce() async throws {
    // given
    let driveClient = GDriveClientSpy()
    initGDriveStorage(driveClient: driveClient)

    // and given
    _ = try await storage?.validateOperations()

    // then
    XCTAssertEqual(driveClient.validateOperationsCallsCount, 1)
  }
}

// MARK: - write test

extension GDriveStorageTests {
  func testWrite() async throws {
    let expectation = XCTestExpectation(description: "GDriveStorage.write(value)")
    let success = try await storage?.write(MockConstants.mockEncryptionKey) ?? false
    XCTAssertTrue(success)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func test_write_willCall_driveWrite_onlyOnce() async throws {
    // given
    let driveClient = GDriveClientSpy()
    initGDriveStorage(driveClient: driveClient)

    // and given
    _ = try await storage?.write("")

    // then
    XCTAssertEqual(driveClient.writeCallsCount, 1)
  }

//  func test_write_willCall_driveWrite_passingCorrectParams() async throws {
//    // given
//    let driveClient = GDriveClientSpy()
//    initGDriveStorage(driveClient: driveClient)
//    let filename = try await storage?.getFilename() ?? ""
//    let value = "test-value"
//
//    // and given
//    _ = try await storage?.write(value)
//
//    // then
//    XCTAssertEqual(driveClient.writeFilenameParam, filename)
//    XCTAssertEqual(driveClient.writeWithContentParam, value)
//  }
}

// MARK: - getFilename test

// extension GDriveStorageTests {
//  func test_getFilename() async throws {
//    // given
//    let filename = try await storage?.getFilename()
//
//    // then
//    XCTAssertEqual(filename, "e927fcd90a6aee8f929cfe0765e00342a50ea0e4e9ef3e4973798a3546a7d45c.txt")
//  }
//
//  func test_getFilename_willThrowCorrectError_whenApiIsNotAvailable() async throws {
//    // given
//    storage?.api = nil
//
//    do {
//      // given
//      _ = try await storage?.getFilename()
//      XCTFail("Expected error not thrown when calling GDriveStorage.getFilename() when there is no api object available.")
//    } catch {
//      // then
//      XCTAssertEqual(error as? GDriveStorageError, GDriveStorageError.portalApiNotConfigured)
//    }
//  }
// }

// MARK: - hash test

// extension GDriveStorageTests {
//  func test_hash() async throws {
//    // given
//    let testValue = "test-value"
//    let hashValue = GDriveStorage.hash(testValue)
//
//    // then
//    XCTAssertEqual(hashValue, "5b1406fffc9de5537eb35a845c99521f26fba0e772d58b42e09f4221b9e043ae")
//  }
// }

// MARK: - encrypt tests

extension GDriveStorageTests {
  func test_encrypt_willCall_encryptionEncrypt_onlyOnce() async throws {
    // given
    let portalEncryption = PortalEncryptionSpy()
    initGDriveStorage(encryption: portalEncryption)

    // and given
    _ = try await storage?.encrypt("")

    // then
    XCTAssertEqual(portalEncryption.encryptCallsCount, 1)
  }

  func test_encrypt_willCall_encryptionEncrypt_passingCorrectParams() async throws {
    // given
    let portalEncryption = PortalEncryptionSpy()
    initGDriveStorage(encryption: portalEncryption)

    let testToEncrypt = "test-text"

    // and given
    _ = try await storage?.encrypt(testToEncrypt)

    // then
    XCTAssertEqual(portalEncryption.encryptValueParam, testToEncrypt)
  }
}

// MARK: - decrypt tests

extension GDriveStorageTests {
  func test_decrypt_willCall_encryptionDecrypt_onlyOnce() async throws {
    // given
    let portalEncryption = PortalEncryptionSpy()
    initGDriveStorage(encryption: portalEncryption)

    // and given
    _ = try await storage?.decrypt("", withKey: "")

    // then
    XCTAssertEqual(portalEncryption.decryptWithPrivateKeyCallsCount, 1)
  }

  func test_decrypt_willCall_encryptionDecrypt_passingCorrectParams() async throws {
    // given
    let portalEncryption = PortalEncryptionSpy()
    initGDriveStorage(encryption: portalEncryption)

    let value = "test-value"
    let privateKey = "test-key"

    // and given
    _ = try await storage?.decrypt(value, withKey: privateKey)

    // then
    XCTAssertEqual(portalEncryption.decryptWithPrivateKeyValueParam, value)
    XCTAssertEqual(portalEncryption.decryptWithPrivateKeyPrivateKeyParam, privateKey)
  }
}

// MARK: - readFirstMatchingKey tests

/// A Drive client that lists files per filename and space, and returns file contents by id.
private final class CandidateDriveClient: GDriveClientProtocol {
  var auth: GoogleAuth?
  var clientId: String?
  var folder: String = ""
  var backupOption: GDriveBackupOption?
  var view: UIViewController?

  var accessToken = MockConstants.mockGoogleAccessToken
  /// File ids keyed by `"<filename>|<useAppDataFolder>"`, newest first.
  var files: [String: [String]] = [:]
  var listErrors: [Bool: Error] = [:]
  /// Errors keyed by `"<filename>|<useAppDataFolder>"`, checked before `listErrors`.
  var listErrorsByName: [String: Error] = [:]
  var contents: [String: String] = [:]
  var readErrors: [String: Error] = [:]
  private(set) var listCalls: [String] = []
  private(set) var readIds: [String] = []

  func delete(_: String) async throws -> Bool { true }
  func getAccessToken() async throws -> String { accessToken }
  func getIdForFilename(_: String, useAppDataFolder _: Bool) async throws -> String { throw GDriveClientError.noFileFound }
  func validateOperations() async throws -> Bool { true }
  func write(_: String, withContent _: String) async throws -> Bool { true }
  func recoverFiles(for _: [String: String], useAppDataFolder _: Bool) async throws -> [String: String] { [:] }

  func read(_ id: String) async throws -> String {
    readIds.append(id)
    if let error = readErrors[id] {
      throw error
    }
    return contents[id] ?? ""
  }

  func listFileIds(named filename: String, useAppDataFolder: Bool) async throws -> [String] {
    listCalls.append("\(filename)|\(useAppDataFolder)")
    if let error = listErrorsByName["\(filename)|\(useAppDataFolder)"] ?? listErrors[useAppDataFolder] {
      throw error
    }
    return files["\(filename)|\(useAppDataFolder)"] ?? []
  }
}

extension GDriveStorageTests {
  /// The MobileSpy hashes: every variant is "347847577" except the iOS one.
  private var defaultHash: String { "347847577" }
  private var iosHash: String { "b04be2b5803a6aec128101a506baafb34a90d16bba8d30133c9f5bd21236ff82" }
  private var keyA: String { String(repeating: "a", count: 64) }
  private var keyB: String { String(repeating: "b", count: 64) }
  private var keyC: String { String(repeating: "c", count: 64) }

  private func candidateStorage(_ backupOption: GDriveBackupOption = .appDataFolder) -> CandidateDriveClient {
    let drive = CandidateDriveClient()
    initGDriveStorage(driveClient: drive)
    storage?.backupOption = backupOption
    return drive
  }

  func test_readFirstMatchingKey_willReturnTheFirstAcceptedKey_tryingFilesNewestFirst() async throws {
    // given
    let drive = candidateStorage()
    drive.files["\(defaultHash)|true"] = ["pending-backup", "active-backup"]
    drive.contents = ["pending-backup": keyA, "active-backup": keyB]
    var tried: [String] = []

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: ["active"]) { candidate in
      tried.append(candidate)
      return candidate == self.keyB
    }

    // then
    XCTAssertEqual(key, keyB)
    XCTAssertEqual(tried, [keyA, keyB])
  }

  func test_readFirstMatchingKey_willTryEveryFilenameVariant_defaultFirst() async throws {
    // given
    let drive = candidateStorage()
    drive.files["\(iosHash)|true"] = ["ios-file"]
    drive.contents = ["ios-file": keyC]

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }

    // then
    XCTAssertEqual(key, keyC)
    XCTAssertEqual(drive.listCalls, ["\(defaultHash)|true", "\(iosHash)|true"])
  }

  func test_readFirstMatchingKey_willSkipFilesWithoutABackupKey_andTrimTheContent() async throws {
    // given
    let drive = candidateStorage()
    drive.files["\(defaultHash)|true"] = ["not-a-key", "key-with-newline"]
    drive.contents = ["not-a-key": "test_value", "key-with-newline": "\(keyA)\n"]
    var tried: [String] = []

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { candidate in
      tried.append(candidate)
      return true
    }

    // then
    XCTAssertEqual(key, keyA)
    XCTAssertEqual(tried, [keyA])
  }

  func test_readFirstMatchingKey_willTryEachKeyOnce_andReturnNil_whenNoKeyIsAccepted() async throws {
    // given
    let drive = candidateStorage()
    drive.files["\(defaultHash)|true"] = ["copy-1", "copy-2"]
    drive.files["\(iosHash)|true"] = ["copy-1"]
    drive.contents = ["copy-1": keyA, "copy-2": keyA]
    var matcherCallsCount = 0

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in
      matcherCallsCount += 1
      return false
    }

    // then
    XCTAssertNil(key)
    XCTAssertEqual(matcherCallsCount, 1)
    XCTAssertEqual(drive.readIds, ["copy-1", "copy-2"])
  }

  func test_readFirstMatchingKey_willThrowUnableToReadFile_whenNoFileExists() async throws {
    // given
    _ = candidateStorage()

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }
      XCTFail("Expected error not thrown when no backup file exists.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, .unableToReadFile)
    }
  }

  func test_readFirstMatchingKey_willThrowUnableToReadFile_whenNoFileHoldsABackupKey() async throws {
    // given
    let drive = candidateStorage()
    drive.files["\(defaultHash)|true"] = ["empty"]

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }
      XCTFail("Expected error not thrown when no backup file holds a key.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, .unableToReadFile)
    }
  }

  func test_readFirstMatchingKey_willTryTheUserFolderAfterTheAppDataFolder_withTheFallbackOption() async throws {
    // given
    let drive = candidateStorage(.appDataFolderWithFallback)
    drive.files["\(defaultHash)|true"] = ["app-data-file"]
    drive.files["\(defaultHash)|false"] = ["user-file"]
    drive.contents = ["app-data-file": keyA, "user-file": keyB]

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { $0 == self.keyB }

    // then
    XCTAssertEqual(key, keyB)
    XCTAssertEqual(drive.listCalls, ["\(defaultHash)|true", "\(iosHash)|true", "\(defaultHash)|false"])
  }

  func test_readFirstMatchingKey_willListOnlyTheAppDataFolder_withTheAppDataFolderOption() async throws {
    // given
    let drive = candidateStorage(.appDataFolder)

    // and given
    _ = try? await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }

    // then
    XCTAssertEqual(drive.listCalls, ["\(defaultHash)|true", "\(iosHash)|true"])
  }

  func test_readFirstMatchingKey_willListOnlyTheUserFolder_withTheGDriveFolderOption() async throws {
    // given
    let drive = candidateStorage(.gdriveFolder(folderName: "folder"))

    // and given
    _ = try? await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }

    // then
    XCTAssertEqual(drive.listCalls, ["\(defaultHash)|false", "\(iosHash)|false"])
  }

  func test_readFirstMatchingKey_willContinueToTheUserFolder_whenListingTheAppDataFolderFails() async throws {
    // given
    let drive = candidateStorage(.appDataFolderWithFallback)
    drive.listErrors[true] = PortalRequestsError.internalServerError("503 - ", url: "list")
    drive.files["\(defaultHash)|false"] = ["user-file"]
    drive.contents = ["user-file": keyB]

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }

    // then
    XCTAssertEqual(key, keyB)
    XCTAssertEqual(drive.listCalls.first, "\(defaultHash)|true")
    XCTAssertTrue(drive.listCalls.contains("\(defaultHash)|false"))
  }

  func test_readFirstMatchingKey_willThrowUnableToReadFile_whenTheAppDataFolderCannotBeListed_andNoFileIsFoundAnywhere() async throws {
    // given
    let drive = candidateStorage(.appDataFolderWithFallback)
    drive.listErrors[true] = PortalRequestsError.internalServerError("503 - ", url: "list")

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }
      XCTFail("Expected error not thrown when no backup file is found in either folder.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, .unableToReadFile)
    }
  }

  func test_readFirstMatchingKey_willThrowUnableToReadFile_insteadOfNoMatch_whenTheAppDataFolderCannotBeListed() async throws {
    // given the active key is in the app data folder, which fails to list, and the user folder
    // still holds the key of a backup made before moving to the app data folder
    let drive = candidateStorage(.appDataFolderWithFallback)
    drive.listErrors[true] = PortalRequestsError.internalServerError("503 - ", url: "list")
    drive.files["\(defaultHash)|false"] = ["pre-migration-file"]
    drive.contents = ["pre-migration-file": keyA]

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in false }
      XCTFail("Expected error not thrown when the app data folder could not be listed.")
    } catch {
      // then the listing failure is reported, not a wrong key
      XCTAssertEqual(error as? GDriveStorageError, .unableToReadFile)
    }
  }

  func test_readFirstMatchingKey_willKeepListingTheOtherAppDataFilenames_whenOneListingFails() async throws {
    // given
    let drive = candidateStorage(.appDataFolderWithFallback)
    drive.listErrorsByName["\(defaultHash)|true"] = PortalRequestsError.internalServerError("503 - ", url: "list")
    drive.files["\(iosHash)|true"] = ["ios-file"]
    drive.contents = ["ios-file": keyB]

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }

    // then
    XCTAssertEqual(key, keyB)
    XCTAssertEqual(drive.listCalls, ["\(defaultHash)|true", "\(iosHash)|true"])
  }

  func test_readFirstMatchingKey_willNotFallBackToTheUserFolder_whenAuthenticationFails() async throws {
    // given
    let drive = candidateStorage(.appDataFolderWithFallback)
    drive.listErrors[true] = GDriveClientError.userNotAuthenticated

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }
      XCTFail("Expected error not thrown when Drive authentication fails.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, .unableToReadFile)
      XCTAssertEqual(drive.listCalls, ["\(defaultHash)|true"])
    }
  }

  func test_readFirstMatchingKey_willPropagateAListingError_withoutTheFallbackOption() async throws {
    // given
    let drive = candidateStorage(.appDataFolder)
    drive.listErrors[true] = PortalRequestsError.internalServerError("503 - ", url: "list")

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }
      XCTFail("Expected error not thrown when listing Drive fails.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, .unableToReadFile)
    }
  }

  func test_readFirstMatchingKey_willSkipAFileDeletedSinceItWasListed() async throws {
    // given
    let drive = candidateStorage()
    drive.files["\(defaultHash)|true"] = ["deleted-file", "active-file"]
    drive.readErrors["deleted-file"] = PortalRequestsError.clientError("404 - File not found", url: "deleted-file")
    drive.contents = ["active-file": keyB]

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }

    // then
    XCTAssertEqual(key, keyB)
  }

  func test_readFirstMatchingKey_willThrowUnableToReadFile_whenAFileCannotBeRead() async throws {
    // given
    let drive = candidateStorage()
    drive.files["\(defaultHash)|true"] = ["unreadable-file", "active-file"]
    drive.readErrors["unreadable-file"] = PortalRequestsError.internalServerError("503 - ", url: "unreadable-file")
    drive.contents = ["active-file": keyB]

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }
      XCTFail("Expected error not thrown when a file cannot be read.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, .unableToReadFile)
    }
  }

  func test_readFirstMatchingKey_willLetConfigurationErrorsThrough() async throws {
    // given
    _ = candidateStorage()
    storage?.api = nil

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }
      XCTFail("Expected error not thrown when the storage has no API.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, .portalApiNotConfigured)
    }
  }

  func test_readFirstMatchingKey_willPropagateAnErrorFromTheMatcher() async throws {
    // given
    let drive = candidateStorage()
    drive.files["\(defaultHash)|true"] = ["first", "second"]
    drive.contents = ["first": keyA, "second": keyB]

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in
        throw MpcError.unableToDecodeShare
      }
      XCTFail("Expected error not thrown when the matcher fails.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .unableToDecodeShare)
      XCTAssertEqual(drive.readIds, ["first"])
    }
  }

  func test_readFirstMatchingKey_willFailOnce_beforeAnyDriveRequest_whenTheAccessTokenIsEmpty() async throws {
    // given
    let drive = candidateStorage()
    drive.accessToken = ""

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }
      XCTFail("Expected error not thrown when the Google access token is empty.")
    } catch {
      // then
      XCTAssertEqual(error as? GDriveStorageError, .unableToReadFile)
      XCTAssertEqual(drive.listCalls, [])
    }
  }
}

// MARK: - readFirstMatchingKey cancellation

extension GDriveStorageTests {
  func test_readFirstMatchingKey_willRethrowACancelledListing_insteadOfMovingOnToTheUserFolder() async throws {
    // given
    let drive = candidateStorage(.appDataFolderWithFallback)
    drive.listErrors[true] = CancellationError()
    drive.files["\(defaultHash)|false"] = ["user-file"]
    drive.contents = ["user-file": keyA]

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }
      XCTFail("Expected error not thrown when listing the app data folder was cancelled.")
    } catch {
      // then
      XCTAssertTrue(error is CancellationError, "Unexpected error: \(error)")
      XCTAssertFalse(drive.listCalls.contains { $0.hasSuffix("|false") })
    }
  }

  func test_readFirstMatchingKey_willRethrowACancelledRequest_unchanged() async throws {
    // given
    let drive = candidateStorage()
    drive.files["\(defaultHash)|true"] = ["file"]
    drive.readErrors["file"] = URLError(.cancelled)

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }
      XCTFail("Expected error not thrown when reading a file was cancelled.")
    } catch {
      // then
      XCTAssertEqual((error as? URLError)?.code, .cancelled)
    }
  }

  func test_readFirstMatchingKey_willStopAtTheNextFile_onceTheTaskIsCancelled() async throws {
    // given
    let drive = candidateStorage()
    drive.files["\(defaultHash)|true"] = ["first", "second"]
    drive.contents = ["first": keyA, "second": keyB]
    let storage = try XCTUnwrap(storage)

    // and given the caller cancels the read while the first key is being tried
    let read = Task {
      try await storage.readFirstMatchingKey(backupSharePairIds: []) { _ in
        withUnsafeCurrentTask { $0?.cancel() }
        return false
      }
    }

    do {
      _ = try await read.value
      XCTFail("Expected error not thrown when the read was cancelled.")
    } catch {
      // then
      XCTAssertTrue(error is CancellationError, "Unexpected error: \(error)")
      XCTAssertEqual(drive.readIds, ["first"])
    }
  }
}
