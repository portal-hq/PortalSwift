//
//  PortalMpcEjectGuardTests.swift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

@testable import PortalSwift
import XCTest

/// Eject is a wallet modification: it never runs alongside a generate, backup, recovery, or
/// another eject, and it always releases the guard when it ends.
final class PortalMpcEjectGuardTests: XCTestCase {
  // `PortalMpc` holds `api` and `keychain` weakly, so the test keeps them alive.
  private var api: PortalApiMock!
  private var keychain: MockPortalKeychain!
  private var storage: GatedStorage!
  private var mpc: PortalMpc!

  override func setUpWithError() throws {
    api = PortalApiMock()
    // The iCloud backup is active under the pair IDs inside `UnitTestMockConstants.decodedShare`,
    // so an eject that checks the pairs of the backup it decrypts accepts it.
    api.client = ClientResponse.stub(
      environment: .stub(backupWithPortalEnabled: true),
      wallets: [
        .stub(id: "ed25519-wallet", backupSharePairs: [.stub(backupMethod: .iCloud, id: "cm0piz2ln000917zs8kkn5ery")], curve: .ED25519),
        .stub(id: "secp256k1-wallet", backupSharePairs: [.stub(backupMethod: .iCloud, id: "cm0piz4i7000216y1ap8rggcb")], curve: .SECP256K1)
      ]
    )
    api.storeClientCipherTextReturnValue = true
    keychain = MockPortalKeychain()
    storage = GatedStorage()
    mpc = PortalMpc(
      credentials: MockConstants.mockCredentials,
      api: api,
      keychain: keychain,
      mobile: MockMobileWrapper()
    )
    mpc.registerBackupMethod(.iCloud, withStorage: storage)
  }

  override func tearDownWithError() throws {
    // Lets any operation a failed test left waiting finish.
    storage.validateOperationsGate?.open()
    storage.readGate?.open()
    mpc = nil
    storage = nil
    keychain = nil
    api = nil
  }

  // MARK: - Eject is rejected while another operation runs

  func test_eject_willThrowWalletModificationAlreadyInProgress_whileABackupRuns() async throws {
    // given a backup waiting on its storage
    let gate = TestGate()
    storage.validateOperationsGate = gate
    let mpc = try XCTUnwrap(self.mpc)
    let backup = Task { try await mpc.backup(.iCloud) }
    await gate.waitUntilEntered()

    do {
      // and given
      _ = try await mpc.eject(.iCloud)
      XCTFail("Expected error not thrown while a backup runs.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .walletModificationAlreadyInProgress)
    }
    XCTAssertEqual(storage.readCallsCount, 0, "The rejected eject must not read the backup.")

    gate.open()
    _ = try? await backup.value
  }

  func test_eject_willThrowWalletModificationAlreadyInProgress_whileAnotherEjectRuns() async throws {
    // given an eject waiting on its storage
    let gate = TestGate()
    storage.readGate = gate
    let mpc = try XCTUnwrap(self.mpc)
    let firstEject = Task { try await mpc.eject(.iCloud) }
    await gate.waitUntilEntered()

    do {
      // and given
      _ = try await mpc.eject(.iCloud)
      XCTFail("Expected error not thrown while another eject runs.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .walletModificationAlreadyInProgress)
    }

    gate.open()
    _ = try await firstEject.value
  }

  // MARK: - Other operations are rejected while an eject runs

  func test_backup_willThrowWalletModificationAlreadyInProgress_whileAnEjectRuns() async throws {
    // given an eject waiting on its storage
    let gate = TestGate()
    storage.readGate = gate
    let mpc = try XCTUnwrap(self.mpc)
    let eject = Task { try await mpc.eject(.iCloud) }
    await gate.waitUntilEntered()

    do {
      // and given
      _ = try await mpc.backup(.iCloud)
      XCTFail("Expected error not thrown while an eject runs.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .walletModificationAlreadyInProgress)
    }
    XCTAssertEqual(storage.validateOperationsCallsCount, 0, "The rejected backup must not touch the storage.")

    gate.open()
    _ = try await eject.value
  }

  func test_recover_willThrowWalletModificationAlreadyInProgress_whileAnEjectRuns() async throws {
    // given an eject waiting on its storage
    let gate = TestGate()
    storage.readGate = gate
    let mpc = try XCTUnwrap(self.mpc)
    let eject = Task { try await mpc.eject(.iCloud) }
    await gate.waitUntilEntered()

    do {
      // and given
      _ = try await mpc.recover(.iCloud, withCipherText: "cipher-text")
      XCTFail("Expected error not thrown while an eject runs.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .walletModificationAlreadyInProgress)
    }

    gate.open()
    _ = try await eject.value
  }

  func test_generate_willThrowWalletModificationAlreadyInProgress_whileAnEjectRuns() async throws {
    // given an eject waiting on its storage
    let gate = TestGate()
    storage.readGate = gate
    let mpc = try XCTUnwrap(self.mpc)
    let eject = Task { try await mpc.eject(.iCloud) }
    await gate.waitUntilEntered()

    do {
      // and given
      _ = try await mpc.generate()
      XCTFail("Expected error not thrown while an eject runs.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .walletModificationAlreadyInProgress)
    }

    gate.open()
    _ = try await eject.value
  }

  // MARK: - Eject releases the guard

  func test_eject_willReleaseTheGuard_afterItSucceeds() async throws {
    // given
    let privateKeys = try await mpc.eject(.iCloud)
    XCTAssertNotNil(privateKeys[.eip155])

    // and given
    let nextPrivateKeys = try await mpc.eject(.iCloud)

    // then
    XCTAssertNotNil(nextPrivateKeys[.eip155])
  }

  func test_eject_willReleaseTheGuard_afterItThrows() async throws {
    // given
    storage.readError = MpcError.noBackupCipherTextFound

    do {
      // and given
      _ = try await mpc.eject(.iCloud)
      XCTFail("Expected the storage error to surface.")
    } catch {
      XCTAssertEqual(error as? MpcError, .noBackupCipherTextFound)
    }

    // when
    storage.readError = nil
    let privateKeys = try await mpc.eject(.iCloud)

    // then
    XCTAssertNotNil(privateKeys[.eip155])
  }

  func test_eject_willReleaseTheGuard_whenItsTaskIsCancelled() async throws {
    // given an eject waiting on its storage
    let gate = TestGate()
    storage.readGate = gate
    let mpc = try XCTUnwrap(self.mpc)
    let eject = Task { try await mpc.eject(.iCloud) }
    await gate.waitUntilEntered()

    // and given its task is cancelled
    eject.cancel()
    gate.open()
    do {
      _ = try await eject.value
      XCTFail("Expected the cancelled eject to throw.")
    } catch {
      XCTAssertTrue(error is CancellationError)
    }

    // when
    storage.readGate = nil
    let privateKeys = try await mpc.eject(.iCloud)

    // then
    XCTAssertNotNil(privateKeys[.eip155])
  }

  func test_eject_willReleaseTheGuard_whenTheBackupMethodIsNotRegistered() async throws {
    do {
      // given
      _ = try await mpc.eject(.GoogleDrive)
      XCTFail("Expected error not thrown for an unregistered backup method.")
    } catch {
      XCTAssertEqual(error as? MpcError, .unexpectedErrorOnEject("Backup method GDRIVE not registered."))
    }

    // when
    let privateKeys = try await mpc.eject(.iCloud)

    // then
    XCTAssertNotNil(privateKeys[.eip155])
  }
}

// MARK: - Test doubles

/// Backup storage whose `validateOperations()` (the first storage call of a backup) and `read()`
/// (the first storage call of an eject) can be held on a gate, so a test can keep an operation
/// running while it starts another.
private final class GatedStorage: PortalStorage, @unchecked Sendable {
  var api: PortalApiProtocol?
  let encryption: PortalEncryptionProtocol = PortalEncryption()

  var validateOperationsGate: TestGate?
  var readGate: TestGate?
  var readError: Error?

  private let lock = NSLock()
  private var _readCallsCount = 0
  private var _validateOperationsCallsCount = 0

  var readCallsCount: Int {
    lock.lock()
    defer { lock.unlock() }
    return _readCallsCount
  }

  var validateOperationsCallsCount: Int {
    lock.lock()
    defer { lock.unlock() }
    return _validateOperationsCallsCount
  }

  func decrypt(_: String, withKey _: String) async throws -> String {
    UnitTestMockConstants.decodedShare
  }

  func delete() async throws -> Bool {
    true
  }

  func encrypt(_: String) async throws -> EncryptData {
    EncryptData(key: "encryption-key", cipherText: "cipher-text")
  }

  func read() async throws -> String {
    incrementReadCallsCount()
    if let readGate {
      await readGate.wait()
    }
    try Task.checkCancellation()
    if let readError {
      throw readError
    }
    return "encryption-key"
  }

  func validateOperations() async throws -> Bool {
    incrementValidateOperationsCallsCount()
    if let validateOperationsGate {
      await validateOperationsGate.wait()
    }
    return true
  }

  func write(_: String) async throws -> Bool {
    true
  }

  private func incrementReadCallsCount() {
    lock.lock()
    _readCallsCount += 1
    lock.unlock()
  }

  private func incrementValidateOperationsCallsCount() {
    lock.lock()
    _validateOperationsCallsCount += 1
    lock.unlock()
  }
}

/// A gate that holds the first caller until the test opens it; every later caller passes straight
/// through, so an operation the guard fails to reject finishes and fails its test instead of
/// hanging it. `waitUntilEntered()` returns once the first caller is waiting.
private final class TestGate: @unchecked Sendable {
  private let lock = NSLock()
  private var isOpen = false
  private var hasBeenEntered = false
  private var waiters: [CheckedContinuation<Void, Never>] = []
  private var enteredWaiters: [CheckedContinuation<Void, Never>] = []

  func wait() async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      lock.lock()
      let isFirstCaller = !hasBeenEntered
      hasBeenEntered = true
      let enteredWaiters = self.enteredWaiters
      self.enteredWaiters = []
      let passesThrough = isOpen || !isFirstCaller
      if !passesThrough {
        waiters.append(continuation)
      }
      lock.unlock()

      enteredWaiters.forEach { $0.resume() }
      if passesThrough {
        continuation.resume()
      }
    }
  }

  func waitUntilEntered() async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      lock.lock()
      let alreadyEntered = hasBeenEntered
      if !alreadyEntered {
        enteredWaiters.append(continuation)
      }
      lock.unlock()

      if alreadyEntered {
        continuation.resume()
      }
    }
  }

  func open() {
    lock.lock()
    isOpen = true
    let waiters = self.waiters
    self.waiters = []
    lock.unlock()

    waiters.forEach { $0.resume() }
  }
}
