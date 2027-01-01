//
//  ICloudStorageTests.swift
//  PortalSwift_Tests
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

@testable import PortalSwift
import XCTest

final class ICloudStorageTests: XCTestCase {
  var storage: ICloudStorage? = nil
  private var portalApi: PortalApiProtocol?

  override func setUpWithError() throws {
    initICloudStorage()
  }

  override func tearDownWithError() throws {
    self.storage = nil
  }
}

// MARK: - Test Helpers

extension ICloudStorageTests {
  func initICloudStorage(
    mobile: Mobile? = nil,
    portalKeyValueStore: PortalKeyValueStoreProtocol? = nil,
    portalEncryption: PortalEncryptionProtocol? = nil
  ) {
    let keyValueStore = portalKeyValueStore ?? MockPortalKeyValueStore()
    let encryption = portalEncryption ?? MockPortalEncryption()
    let mobileSpy = mobile ?? MobileSpy()
    self.storage = ICloudStorage(mobile: mobileSpy, encryption: encryption, keyValueStore: keyValueStore)
    self.portalApi = PortalApi(apiKey: MockConstants.mockApiKey, requests: MockPortalRequests())
    self.storage?.api = self.portalApi
  }
}

// MARK: - delete tests

extension ICloudStorageTests {
  func testDelete() async throws {
    let expectation = XCTestExpectation(description: "ICloudStorage.delete()")
    let success = try await storage?.delete() ?? false
    XCTAssertTrue(success)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func test_delete_willCall_portalKeyValueStoreDelete_onlyOnce() async throws {
    // given
    let portalKeyValueStore = PortalKeyValueStoreSpy()
    initICloudStorage(portalKeyValueStore: portalKeyValueStore)

    // and given
    _ = try await storage?.delete()

    // then
    XCTAssertEqual(portalKeyValueStore.deleteCallsCount, 1)
  }
}

// MARK: - read tests

extension ICloudStorageTests {
  func testRead() async throws {
    let expectation = XCTestExpectation(description: "ICloudStorage.read()")
    let result = try await storage?.read()
    XCTAssertEqual(result, MockConstants.mockEncryptionKey)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func test_read_willCall_portalKeyValueStoreRead_onlyOnce() async throws {
    // given
    let portalKeyValueStore = PortalKeyValueStoreSpy()
    initICloudStorage(portalKeyValueStore: portalKeyValueStore)

    // and given
    portalKeyValueStore.readReturnValue = "some-other-value"

    // and given
    _ = try await storage?.read()

    // then
    XCTAssertEqual(portalKeyValueStore.readCallsCount, 1)
  }
}

// MARK: - write tests

extension ICloudStorageTests {
  func testWrite() async throws {
    let expectation = XCTestExpectation(description: "ICloudStorage.write()")
    let success = try await storage?.write(MockConstants.mockEncryptionKey) ?? false
    XCTAssertTrue(success)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func test_write_willCall_portalKeyValueStoreWrite_onlyOnce() async throws {
    // given
    let portalKeyValueStore = PortalKeyValueStoreSpy()
    initICloudStorage(portalKeyValueStore: portalKeyValueStore)

    // and given
    _ = try await storage?.write("")

    // then
    XCTAssertEqual(portalKeyValueStore.writeCallsCount, 1)
  }
}

// MARK: - validateOperations tests

extension ICloudStorageTests {
  func test_validateOperations_willCall_portalKeyValueStoreWrite_onlyOnce() async throws {
    // given
    let portalKeyValueStore = PortalKeyValueStoreSpy()
    portalKeyValueStore.readReturnValue = "test_value"
    initICloudStorage(portalKeyValueStore: portalKeyValueStore)

    // and given
    _ = try await storage?.validateOperations()

    // then
    XCTAssertEqual(portalKeyValueStore.writeCallsCount, 1)
  }

  func test_validateOperations_willCall_portalKeyValueStoreRead_onlyOnce() async throws {
    // given
    let portalKeyValueStore = PortalKeyValueStoreSpy()
    portalKeyValueStore.readReturnValue = "test_value"
    initICloudStorage(portalKeyValueStore: portalKeyValueStore)

    // and given
    _ = try await storage?.validateOperations()

    // then
    XCTAssertEqual(portalKeyValueStore.readCallsCount, 1)
  }

  func test_validateOperations_willCall_portalKeyValueStoreDelete_onlyOnce() async throws {
    // given
    let portalKeyValueStore = PortalKeyValueStoreSpy()
    portalKeyValueStore.readReturnValue = "test_value"
    initICloudStorage(portalKeyValueStore: portalKeyValueStore)

    // and given
    _ = try await storage?.validateOperations()

    // then
    XCTAssertEqual(portalKeyValueStore.deleteCallsCount, 1)
  }
}

// MARK: - encrypt tests

extension ICloudStorageTests {
  func testEncrypt() async throws {
    let expectation = XCTestExpectation(description: "PasswordStorage.write(value)")
    let shareData = try JSONEncoder().encode(MockConstants.mockWalletSigningShare)
    guard let shareString = String(data: shareData, encoding: .utf8) else {
      throw PasswordStorageError.unableToEncodeData
    }
    let encryptedData = try await storage?.encrypt(shareString)
    XCTAssertEqual(encryptedData, MockConstants.mockEncryptData)
    expectation.fulfill()
    await fulfillment(of: [expectation], timeout: 5.0)
  }

  func test_encrypt_willCall_encryptionEncrypt_onlyOnce() async throws {
    // given
    let portalEncryption = PortalEncryptionSpy()
    initICloudStorage(portalEncryption: portalEncryption)

    // and given
    _ = try await storage?.encrypt("")

    // then
    XCTAssertEqual(portalEncryption.encryptCallsCount, 1)
  }

  func test_encrypt_willCall_encryptionEncrypt_passingCorrectParams() async throws {
    // given
    let portalEncryption = PortalEncryptionSpy()
    initICloudStorage(portalEncryption: portalEncryption)

    let testToEncrypt = "test-text"

    // and given
    _ = try await storage?.encrypt(testToEncrypt)

    // then
    XCTAssertEqual(portalEncryption.encryptValueParam, testToEncrypt)
  }
}

// MARK: - decrypt tests

extension ICloudStorageTests {
  func testDecrypt() async throws {
    let expectation = XCTestExpectation(description: "iCloudStorage.write(value)")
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

  func test_decrypt_willCall_encryptionDecrypt_onlyOnce() async throws {
    // given
    let portalEncryption = PortalEncryptionSpy()
    initICloudStorage(portalEncryption: portalEncryption)

    // and given
    _ = try await storage?.decrypt("", withKey: "")

    // then
    XCTAssertEqual(portalEncryption.decryptWithPrivateKeyCallsCount, 1)
  }

  func test_decrypt_willCall_encryptionDecrypt_passingCorrectParams() async throws {
    // given
    let portalEncryption = PortalEncryptionSpy()
    initICloudStorage(portalEncryption: portalEncryption)

    let value = "test-value"
    let privateKey = "test-key"

    // and given
    _ = try await storage?.decrypt(value, withKey: privateKey)

    // then
    XCTAssertEqual(portalEncryption.decryptWithPrivateKeyValueParam, value)
    XCTAssertEqual(portalEncryption.decryptWithPrivateKeyPrivateKeyParam, privateKey)
  }
}

// MARK: - labelled backup key tests

/// An in-memory iCloud key-value store. Keys in `droppedKeys` accept writes but never keep them,
/// like a store over its quota.
private final class InMemoryKeyValueStore: PortalKeyValueStoreProtocol {
  var values: [String: String] = [:]
  var droppedKeys: Set<String> = []
  private(set) var readKeys: [String] = []

  func delete(_ key: String) -> Bool {
    values[key] = nil
    return true
  }

  func read(_ key: String) -> String {
    readKeys.append(key)
    return values[key] ?? ""
  }

  func write(_ key: String, value: String) -> Bool {
    if !droppedKeys.contains(key) {
      values[key] = value
    }
    return true
  }
}

extension ICloudStorageTests {
  /// The MobileSpy hashes: every variant is "347847577" except the iOS one.
  private var defaultKey: String { "347847577" }
  private var iosKey: String { "b04be2b5803a6aec128101a506baafb34a90d16bba8d30133c9f5bd21236ff82" }
  private var keyA: String { String(repeating: "a", count: 64) }
  private var keyB: String { String(repeating: "b", count: 64) }

  private func labelledStorage() -> InMemoryKeyValueStore {
    let store = InMemoryKeyValueStore()
    initICloudStorage(portalKeyValueStore: store)
    return store
  }

  func test_writeWithPairIds_willStoreOneKeyPerPair_withoutTouchingTheLegacyKey() async throws {
    // given
    let store = labelledStorage()
    store.values[defaultKey] = keyA

    // and given
    let success = try await storage?.write(keyB, backupSharePairIds: ["pair-ed", "pair-secp"])

    // then
    XCTAssertEqual(success, true)
    XCTAssertEqual(store.values["\(defaultKey).pair-ed"], keyB)
    XCTAssertEqual(store.values["\(defaultKey).pair-secp"], keyB)
    XCTAssertEqual(store.values[defaultKey], keyA)
  }

  func test_writeWithPairIds_willThrow_whenTheKeyIsNotKept() async throws {
    // given
    let store = labelledStorage()
    store.droppedKeys = ["\(defaultKey).pair-secp"]

    do {
      // and given
      _ = try await storage?.write(keyB, backupSharePairIds: ["pair-secp"])
      XCTFail("Expected error not thrown when iCloud does not keep the written key.")
    } catch {
      // then
      guard case .failedValidateOperations = error as? ICloudStorage.ICloudStorageError else {
        return XCTFail("Unexpected error: \(error)")
      }
    }
  }

  func test_writeWithPairIds_willThrow_whenThePairKeyExceeds64Bytes() async throws {
    // given
    _ = labelledStorage()
    let longPairId = String(repeating: "p", count: 60)

    do {
      // and given
      _ = try await storage?.write(keyB, backupSharePairIds: [longPairId])
      XCTFail("Expected error not thrown for a key longer than 64 bytes.")
    } catch {
      // then
      guard case .unableToDeriveKey = error as? ICloudStorage.ICloudStorageError else {
        return XCTFail("Unexpected error: \(error)")
      }
    }
  }

  func test_writeWithoutPairIds_willThrow_withoutTouchingTheLegacyKey() async throws {
    // given
    let store = labelledStorage()
    store.values[defaultKey] = keyA

    do {
      // and given
      _ = try await storage?.write(keyB, backupSharePairIds: [])
      XCTFail("Expected error not thrown for a labelled write without pair ids.")
    } catch {
      // then
      guard case .unableToDeriveKey = error as? ICloudStorage.ICloudStorageError else {
        return XCTFail("Unexpected error: \(error)")
      }
      XCTAssertEqual(store.values, [defaultKey: keyA])
    }
  }

  func test_writeWithPairIds_willFitTheLongestRealKey_withinTheKeyValueStoreLimit() async throws {
    // given the longest `default` hash the binary returns (an int32 in decimal, sign included)
    // and a 25-character cuid pair id
    let longestDefaultHash = "-2147483648"
    let pairId = "cm2manx1r000817zzc0ddcogh"
    let mobile = MobileSpy()
    mobile.mobileGetCustodianIdClientIdHashesReturnValue = "{\"data\":{\"android\":\"\(longestDefaultHash)\",\"default\":\"\(longestDefaultHash)\",\"ios\":\"\(iosKey)\",\"react_native\":\"\(longestDefaultHash)\",\"web_sdk\":\"\(longestDefaultHash)\"}}"
    let store = InMemoryKeyValueStore()
    initICloudStorage(mobile: mobile, portalKeyValueStore: store)

    // and given
    let success = try await storage?.write(keyB, backupSharePairIds: [pairId])

    // then
    let key = "\(longestDefaultHash).\(pairId)"
    XCTAssertEqual(success, true)
    XCTAssertEqual(key.utf8.count, 37)
    XCTAssertEqual(store.values[key], keyB)
  }

  func test_readFirstMatchingKey_willTryTheActivePairKeyFirst_thenTheLegacyKey() async throws {
    // given
    let store = labelledStorage()
    store.values["\(defaultKey).active"] = keyA
    store.values[defaultKey] = keyB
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

  func test_readFirstMatchingKey_willIgnoreAPendingBackupsKey() async throws {
    // given an interrupted re-backup left its key under its own pair id
    let store = labelledStorage()
    store.values["\(defaultKey).pending"] = keyA
    store.values[defaultKey] = keyB
    var tried: [String] = []

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: ["active"]) { candidate in
      tried.append(candidate)
      return true
    }

    // then
    XCTAssertEqual(key, keyB)
    XCTAssertEqual(tried, [keyB])
  }

  func test_readFirstMatchingKey_willReadTheLegacyKeysDefaultFirst() async throws {
    // given an older iOS SDK wrote the iOS hash key
    let store = labelledStorage()
    store.values[iosKey] = keyA

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: []) { _ in true }

    // then
    XCTAssertEqual(key, keyA)
    XCTAssertEqual(store.readKeys, [defaultKey, iosKey])
  }

  func test_readFirstMatchingKey_willSkipValuesThatAreNotKeys_andReturnNil_whenNoKeyIsAccepted() async throws {
    // given
    let store = labelledStorage()
    store.values["\(defaultKey).active"] = "test_value"
    store.values[defaultKey] = keyB
    var tried: [String] = []

    // and given
    let key = try await storage?.readFirstMatchingKey(backupSharePairIds: ["active"]) { candidate in
      tried.append(candidate)
      return false
    }

    // then
    XCTAssertNil(key)
    XCTAssertEqual(tried, [keyB])
  }

  func test_readFirstMatchingKey_willThrowUnableToReadFile_whenNoKeyIsStored() async throws {
    // given
    _ = labelledStorage()

    do {
      // and given
      _ = try await storage?.readFirstMatchingKey(backupSharePairIds: ["active"]) { _ in true }
      XCTFail("Expected error not thrown when iCloud holds no key.")
    } catch {
      // then
      guard case .unableToReadFile = error as? ICloudStorage.ICloudStorageError else {
        return XCTFail("Unexpected error: \(error)")
      }
    }
  }

  func test_promoteBackupKey_willCopyTheNewKeyToTheLegacyKeys() async throws {
    // given an older SDK left keys under the default and iOS hashes
    let store = labelledStorage()
    store.values["\(defaultKey).new-ed"] = keyB
    store.values["\(defaultKey).new-secp"] = keyB
    store.values[defaultKey] = keyA
    store.values[iosKey] = keyA

    // and given
    try await storage?.promoteBackupKey(backupSharePairIds: ["new-ed", "new-secp"])

    // then
    XCTAssertEqual(store.values[defaultKey], keyB)
    XCTAssertEqual(store.values[iosKey], keyB)
  }

  func test_promoteBackupKey_willWriteTheDefaultKeyOnly_whenNoOtherLegacyKeyExists() async throws {
    // given
    let store = labelledStorage()
    store.values["\(defaultKey).new"] = keyB

    // and given
    try await storage?.promoteBackupKey(backupSharePairIds: ["new"])

    // then
    XCTAssertEqual(store.values[defaultKey], keyB)
    XCTAssertNil(store.values[iosKey])
  }

  func test_promoteBackupKey_willThrow_andLeaveTheLegacyKey_whenThePairsHoldDifferentKeys() async throws {
    // given
    let store = labelledStorage()
    store.values["\(defaultKey).new-ed"] = keyA
    store.values["\(defaultKey).new-secp"] = keyB
    store.values[defaultKey] = keyA

    // and given
    do {
      try await storage?.promoteBackupKey(backupSharePairIds: ["new-ed", "new-secp"])
      XCTFail("Expected error not thrown when the pairs do not share one key.")
    } catch {
      // then
      XCTAssertEqual(store.values[defaultKey], keyA)
    }
  }

  func test_deleteBackupKeys_willDeleteOnlyThePairKeys() async throws {
    // given
    let store = labelledStorage()
    store.values["\(defaultKey).old"] = keyA
    store.values["\(defaultKey).new"] = keyB
    store.values[defaultKey] = keyA

    // and given
    try await storage?.deleteBackupKeys(backupSharePairIds: ["old"])

    // then
    XCTAssertNil(store.values["\(defaultKey).old"])
    XCTAssertEqual(store.values["\(defaultKey).new"], keyB)
    XCTAssertEqual(store.values[defaultKey], keyA)
  }

  func test_keys_willFollowTheSignedInClient() async throws {
    // given a storage that already computed the keys of one client
    let store = InMemoryKeyValueStore()
    let mobile = MobileSpy()
    initICloudStorage(mobile: mobile, portalKeyValueStore: store)
    let api = PortalApiMock()
    api.client = ClientResponse.stub(id: "client-1")
    storage?.api = api
    _ = try await storage?.write(keyA, backupSharePairIds: ["pair"])

    // and given another client signs in on the same Portal
    api.client = ClientResponse.stub(id: "client-2")
    _ = try await storage?.write(keyB, backupSharePairIds: ["pair"])

    // then the hashes were computed again for the new client
    XCTAssertEqual(mobile.mobileGetCustodianIdClientIdHashesCallsCount, 2)
    XCTAssertTrue(mobile.mobileGetCustodianIdClientIdHashesCustodianIdClientIdJSONParam?.contains("client-2") ?? false)
  }
}
