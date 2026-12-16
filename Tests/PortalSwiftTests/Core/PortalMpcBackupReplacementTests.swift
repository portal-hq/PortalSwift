//
//  PortalMpcBackupReplacementTests.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

@testable import PortalSwift
import XCTest

/// Re-backups keep the previous backup recoverable until the new one completes: the new key is
/// stored next to the active one, completion is confirmed with Portal, and only then is the
/// previous key replaced.
final class PortalMpcBackupReplacementTests: XCTestCase {
  var api: BackupReplacementApi!
  var storage: LabelledKeyStorage!
  var mobile: MobileSpy!
  /// `PortalMpc` holds the API and the keychain weakly, so the test keeps them alive.
  var keychain: MockPortalKeychain!
  var mpc: PortalMpc!
  var statuses: [MpcStatuses] = []

  let newIds = ["new-ed", "new-secp"]
  let oldIds = ["old-ed", "old-secp"]

  override func setUpWithError() throws {
    api = BackupReplacementApi()
    storage = LabelledKeyStorage()
    mobile = MobileSpy()
    mobile.mobileBackupEd25519ReturnValue = try Self.rotateResult(backupSharePairId: "new-ed")
    mobile.mobileBackupSecp256k1ReturnValue = try Self.rotateResult(backupSharePairId: "new-secp")
    keychain = MockPortalKeychain()
    mpc = PortalMpc(credentials: MockCredentials(), api: api, keychain: keychain, mobile: mobile)
    mpc.registerBackupMethod(.iCloud, withStorage: storage)
    mpc.backupCompletionReadBackDelays = [0, 0]
    statuses = []
  }

  override func tearDownWithError() throws {
    api = nil
    storage = nil
    mobile = nil
    keychain = nil
    mpc = nil
  }

  // MARK: - Helpers

  /// A client whose active iCloud backup is `ids` (ED25519 pair first).
  func client(active ids: [String], portalManaged: Bool) -> ClientResponse {
    ClientResponse.stubWithActiveBackup(
      .iCloud,
      ed25519PairId: ids[0],
      secp256k1PairId: ids[1],
      backupWithPortalEnabled: portalManaged
    )
  }

  /// The client before the backup lists the old pairs, every later read the new ones.
  func givenTheBackupCompletes(portalManaged: Bool) {
    api.getClientResults = [
      .success(client(active: oldIds, portalManaged: portalManaged)),
      .success(client(active: newIds, portalManaged: portalManaged))
    ]
  }

  func givenTheOldPairsAreDeleted() {
    for id in oldIds {
      api.cipherTextReadErrors[id] = PortalRequestsError.clientError("404 - {\"message\":\"backupSharePair does not exist.\"}", url: id)
    }
  }

  func backup() async throws -> PortalMpcBackupResponse {
    try await mpc.backup(.iCloud) { status in
      self.statuses.append(status.status)
    }
  }

  static func rotateResult(backupSharePairId: String?) throws -> String {
    var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(MockConstants.mockRotateResult.utf8)) as? [String: Any])
    var data = try XCTUnwrap(object["data"] as? [String: Any])
    var share = try XCTUnwrap(data["share"] as? [String: Any])
    share["backupSharePairId"] = backupSharePairId
    data["share"] = share
    object["data"] = data
    let encoded = try JSONSerialization.data(withJSONObject: object)
    return try XCTUnwrap(String(data: encoded, encoding: .utf8))
  }
}

// MARK: - backup keeps the active backup until completion

extension PortalMpcBackupReplacementTests {
  func test_backup_willStoreTheNewKeyUnderItsOwnPairIds_withoutTouchingTheActiveKey() async throws {
    // given a self-managed backup, which completes only through the storage callback
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]

    // and given
    let response = try await backup()

    // then
    XCTAssertEqual(storage.writes.map(\.backupSharePairIds), [newIds])
    XCTAssertEqual(response.shareIds, newIds)
    XCTAssertEqual(storage.promotions, [])
    XCTAssertEqual(storage.deletions, [])
    XCTAssertEqual(api.updateShareStatusCalls.map(\.status), [.STORED_CLIENT_BACKUP_SHARE_KEY])
    XCTAssertEqual(api.storedCipherTextIds, [])
  }

  func test_backup_willThrow_withoutWritingAKey_whenTheMpcBackupReturnsNoPairId() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    mobile.mobileBackupSecp256k1ReturnValue = try Self.rotateResult(backupSharePairId: nil)

    do {
      // and given
      _ = try await backup()
      XCTFail("Expected error not thrown when the MPC backup returns no backup share pair id.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .unableToDeriveBackupSharePairId("SECP256K1"))
      XCTAssertEqual(storage.writes.count, 0)
    }
  }

  func test_backup_willThrow_withoutWritingAKey_whenTheClientHasNoWallets() async throws {
    // given
    api.getClientResults = [.success(ClientResponse.stub(wallets: []))]

    do {
      // and given
      _ = try await backup()
      XCTFail("Expected error not thrown when the client has no wallets.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .clientInformationUnavailable)
      XCTAssertEqual(storage.writes.count, 0)
      XCTAssertEqual(mobile.mobileBackupSecp256k1CallsCount, 0)
    }
  }

  func test_backup_willReleaseTheWalletLock_whenTheStorageWriteFails() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    storage.writeError = MpcError.unexpectedErrorOnBackup("write failed")

    // and given
    _ = try? await backup()
    storage.writeError = nil
    _ = try await backup()

    // then
    XCTAssertEqual(storage.writes.count, 1)
  }
}

// MARK: - Portal-managed backups

extension PortalMpcBackupReplacementTests {
  func test_backup_portalManaged_willStoreEveryCipherText_confirm_thenPromoteAndDeleteTheReplacedKeys() async throws {
    // given
    givenTheBackupCompletes(portalManaged: true)
    givenTheOldPairsAreDeleted()

    // and given
    _ = try await backup()

    // then
    XCTAssertEqual(api.storedCipherTextIds, newIds)
    XCTAssertEqual(storage.promotions, [newIds])
    XCTAssertEqual(storage.deletions, [oldIds])
    XCTAssertEqual(statuses.last, .done)
  }

  func test_backup_portalManaged_willKeepAReplacedKey_unlessPortalReportsItsPairAsDeleted() async throws {
    // given only the ED25519 pair is gone; the other read answers with a cipher text
    givenTheBackupCompletes(portalManaged: true)
    api.cipherTextReadErrors["old-ed"] = PortalRequestsError.clientError("404 - ", url: "old-ed")
    api.cipherTexts["old-secp"] = "old-cipher"

    // and given
    _ = try await backup()

    // then
    XCTAssertEqual(storage.deletions, [["old-ed"]])
  }

  func test_backup_portalManaged_willKeepAReplacedKey_whenItsPairAnswersWithoutACipherText() async throws {
    // given a pending or legacy pair answers `{cipherText: null}`, which fails to decode
    givenTheBackupCompletes(portalManaged: true)
    for id in oldIds {
      api.cipherTextReadErrors[id] = DecodingError.valueNotFound(String.self, .init(codingPath: [], debugDescription: "null"))
    }

    // and given
    _ = try await backup()

    // then
    XCTAssertEqual(storage.promotions, [newIds])
    XCTAssertEqual(storage.deletions, [])
  }

  func test_backup_portalManaged_willThrowAndKeepTheReplacedKeys_whenPortalStillListsThePreviousBackup() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: true))]
    givenTheOldPairsAreDeleted()

    do {
      // and given
      _ = try await backup()
      XCTFail("Expected error not thrown when Portal still lists the previous backup.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .backupCompletionNotConfirmed("new-ed, new-secp"))
      XCTAssertEqual(storage.promotions, [])
      XCTAssertEqual(storage.deletions, [])
      XCTAssertFalse(statuses.contains(.done))
    }
  }

  func test_backup_portalManaged_willResolveWithoutCleanup_whenTheCompletionCannotBeReadBack() async throws {
    // given
    api.getClientResults = [
      .success(client(active: oldIds, portalManaged: true)),
      .failure(URLError(.notConnectedToInternet))
    ]
    givenTheOldPairsAreDeleted()

    // and given
    _ = try await backup()

    // then
    XCTAssertEqual(storage.promotions, [])
    XCTAssertEqual(storage.deletions, [])
    XCTAssertEqual(statuses.last, .done)
  }

  func test_backup_portalManaged_willStoreNoFurtherCipherText_andNotReportDone_afterAFailedStore() async throws {
    // given
    givenTheBackupCompletes(portalManaged: true)
    api.storeErrors["new-ed"] = URLError(.timedOut)

    do {
      // and given
      _ = try await backup()
      XCTFail("Expected error not thrown when storing the cipher text fails.")
    } catch {
      // then
      XCTAssertEqual((error as? URLError)?.code, .timedOut)
      XCTAssertEqual(api.storeAttempts, ["new-ed"])
      XCTAssertEqual(storage.promotions, [])
      XCTAssertFalse(statuses.contains(.done))
    }
  }

  func test_backup_portalManaged_willRejectWithoutCleanup_whenTheSecondPairFailsToStore() async throws {
    // given
    givenTheBackupCompletes(portalManaged: true)
    givenTheOldPairsAreDeleted()
    api.storeErrors["new-secp"] = URLError(.networkConnectionLost)

    do {
      // and given
      _ = try await backup()
      XCTFail("Expected error not thrown when the second pair fails to store.")
    } catch {
      // then
      XCTAssertEqual(api.storeAttempts, newIds)
      XCTAssertEqual(storage.promotions, [])
      XCTAssertEqual(storage.deletions, [])
    }
  }

  func test_backup_portalManaged_willTreatALostStoreResponseAsStored_whenPortalHoldsThisCipherText() async throws {
    // given the request was committed but its response was lost
    givenTheBackupCompletes(portalManaged: true)
    api.storeErrors["new-ed"] = URLError(.networkConnectionLost)
    api.commitDespiteStoreError = true

    // and given
    _ = try await backup()

    // then
    XCTAssertEqual(api.storeAttempts, newIds)
    XCTAssertEqual(storage.promotions, [newIds])
  }

  func test_backup_portalManaged_willRejectALostStoreResponse_whenPortalHoldsAnotherCipherText() async throws {
    // given
    givenTheBackupCompletes(portalManaged: true)
    api.storeErrors["new-ed"] = URLError(.networkConnectionLost)
    api.cipherTexts["new-ed"] = "another-cipher-text"

    do {
      // and given
      _ = try await backup()
      XCTFail("Expected error not thrown when Portal holds another cipher text.")
    } catch {
      // then
      XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost)
      XCTAssertEqual(api.storeAttempts, ["new-ed"])
    }
  }

  func test_backup_portalManaged_willReadTheClientFresh_withTheOperationsTraceId() async throws {
    // given
    givenTheBackupCompletes(portalManaged: true)

    // and given
    let response = try await backup()

    // then
    XCTAssertEqual(api.getClientTraceIds, [response.traceId, response.traceId])
    XCTAssertTrue(api.cipherTextReadTraceIds.allSatisfy { $0 == response.traceId })
  }
}

// MARK: - storage callback

extension PortalMpcBackupReplacementTests {
  func test_completeBackup_willCompleteExactlyThisBackup_thenPromoteAndDeleteTheReplacedKeys() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let response = try await backup()
    api.getClientResults = [.success(client(active: newIds, portalManaged: false))]
    givenTheOldPairsAreDeleted()

    // and given
    try await XCTUnwrap(response.completeBackup)()

    // then
    XCTAssertEqual(api.updateShareStatusCalls.last?.status, .STORED_CLIENT_BACKUP_SHARE)
    XCTAssertEqual(api.updateShareStatusCalls.last?.ids, newIds)
    XCTAssertEqual(storage.promotions, [newIds])
    XCTAssertEqual(storage.deletions, [oldIds])
    XCTAssertEqual(api.refreshClientCallsCount, 2)
  }

  func test_completeBackup_willKeepTheReplacedKeys_whenTheCompletionFails_andCompleteOnARetry() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let response = try await backup()
    let completeBackup = try XCTUnwrap(response.completeBackup)
    api.updateShareStatusError = URLError(.timedOut)
    givenTheOldPairsAreDeleted()

    // and given the first attempt fails and Portal still lists the previous backup
    do {
      try await completeBackup()
      XCTFail("Expected error not thrown when the completion request fails.")
    } catch {
      XCTAssertEqual((error as? URLError)?.code, .timedOut)
      XCTAssertEqual(storage.promotions, [])
      XCTAssertEqual(storage.deletions, [])
    }

    // and given the retry succeeds
    api.updateShareStatusError = nil
    api.getClientResults = [.success(client(active: newIds, portalManaged: false))]
    try await completeBackup()

    // then
    XCTAssertEqual(storage.promotions, [newIds])
    XCTAssertEqual(storage.deletions, [oldIds])
  }

  func test_completeBackup_willSucceed_whenALostCompletionResponseWasCommitted() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let response = try await backup()
    api.updateShareStatusError = URLError(.networkConnectionLost)
    api.getClientResults = [.success(client(active: newIds, portalManaged: false))]

    // and given
    try await XCTUnwrap(response.completeBackup)()

    // then
    XCTAssertEqual(storage.promotions, [newIds])
  }

  func test_completeBackup_willPropagateA404_andKeepTheReplacedKeys_whenANewerBackupReplacedThePairs() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let response = try await backup()
    let notFound = PortalRequestsError.clientError("404 - {\"message\":\"Backup share pair does not exist\"}", url: "pairs")
    api.updateShareStatusError = notFound
    api.getClientResults = [.success(client(active: ["newer-ed", "newer-secp"], portalManaged: false))]

    do {
      // and given
      try await XCTUnwrap(response.completeBackup)()
      XCTFail("Expected error not thrown when a newer backup replaced the pairs.")
    } catch {
      // then
      XCTAssertEqual(error as? PortalRequestsError, notFound)
      XCTAssertEqual(storage.promotions, [])
      XCTAssertEqual(storage.deletions, [])
    }
  }

  func test_completeBackup_willThrowBackupCompletionNotConfirmed_whenPortalListsAnotherBackup() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let response = try await backup()

    do {
      // and given Portal accepted the request but still lists the previous backup
      try await XCTUnwrap(response.completeBackup)()
      XCTFail("Expected error not thrown when Portal does not list the backup as active.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .backupCompletionNotConfirmed("new-ed, new-secp"))
      XCTAssertEqual(storage.promotions, [])
    }
  }

  func test_completeBackup_willResolveWithoutCleanup_whenTheCompletionCannotBeReadBack() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let response = try await backup()
    api.getClientResults = [.failure(URLError(.notConnectedToInternet))]
    givenTheOldPairsAreDeleted()

    // and given
    try await XCTUnwrap(response.completeBackup)()

    // then
    XCTAssertEqual(api.updateShareStatusCalls.last?.status, .STORED_CLIENT_BACKUP_SHARE)
    XCTAssertEqual(storage.promotions, [])
    XCTAssertEqual(storage.deletions, [])
  }

  func test_completeBackup_willLeaveTheSameState_whenCalledTwice() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let response = try await backup()
    let completeBackup = try XCTUnwrap(response.completeBackup)
    api.getClientResults = [.success(client(active: newIds, portalManaged: false))]
    givenTheOldPairsAreDeleted()

    // and given
    try await completeBackup()
    try await completeBackup()

    // then
    XCTAssertEqual(storage.promotions, [newIds, newIds])
    XCTAssertEqual(api.updateShareStatusCalls.filter { $0.status == .STORED_CLIENT_BACKUP_SHARE }.map(\.ids), [newIds, newIds])
  }

  func test_completeBackup_portalManaged_willReturnRightAway_withoutReadingTheClientOrCompletingAnything() async throws {
    // given
    givenTheBackupCompletes(portalManaged: true)
    givenTheOldPairsAreDeleted()
    let response = try await backup()
    let readsAfterBackup = api.getClientTraceIds.count
    let callsAfterBackup = api.updateShareStatusCalls.count

    // and given
    try await XCTUnwrap(response.completeBackup)()

    // then
    XCTAssertEqual(api.getClientTraceIds.count, readsAfterBackup)
    XCTAssertEqual(api.updateShareStatusCalls.count, callsAfterBackup)
    XCTAssertEqual(storage.promotions, [newIds])
    XCTAssertEqual(storage.deletions, [oldIds])
  }

  func test_completeBackup_willThrowWalletModificationAlreadyInProgress_whileAnotherOperationRuns() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let response = try await backup()
    let completeBackup = try XCTUnwrap(response.completeBackup)
    let gate = Gate()
    api.updateShareStatusGate = gate
    api.getClientResults = [.success(client(active: newIds, portalManaged: false))]

    // and given a first completion is waiting on Portal
    let first = Task { try await completeBackup() }
    await gate.waitUntilEntered()

    do {
      try await completeBackup()
      XCTFail("Expected error not thrown while another completion runs.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .walletModificationAlreadyInProgress)
    }

    // and the first one still finishes and releases the lock
    gate.open()
    try await first.value
    try await completeBackup()
  }
}

// MARK: - Portal storage callback

extension PortalMpcBackupReplacementTests {
  func test_portalBackupWalletWithResult_willReturnThePairIds_andRunTheMpcCompletion() async throws {
    // given
    var completeBackupCallsCount = 0
    let mpcSpy = PortalMpcSpy()
    mpcSpy.backupReturnValue = PortalMpcBackupResponse(
      cipherText: "cipher",
      shareIds: newIds,
      traceId: "trace",
      completeBackup: { completeBackupCallsCount += 1 }
    )
    let portalApiSpy = PortalApiSpy()
    let portal = try Portal(
      MockConstants.mockApiKey,
      withRpcConfig: ["eip155:11155111": "https://\(MockConstants.mockHost)/test-rpc"],
      api: portalApiSpy,
      binary: MockMobileWrapper(),
      gDrive: MockGDriveStorage(),
      iCloud: MockICloudStorage(),
      keychain: MockPortalKeychain(),
      mpc: mpcSpy,
      passwords: MockPasswordStorage()
    )

    // and given
    let result = try await portal.backupWalletWithResult(.iCloud)
    try await result.storageCallback()
    let (_, storageCallback) = try await portal.backupWallet(.iCloud)
    try await storageCallback()

    // then
    XCTAssertEqual(result.cipherText, "cipher")
    XCTAssertEqual(result.backupSharePairIds, newIds)
    XCTAssertEqual(completeBackupCallsCount, 2)
    XCTAssertEqual(portalApiSpy.updateShareStatusCallsCount, 0)
  }
}

// MARK: - completion read-back and best-effort refresh

extension PortalMpcBackupReplacementTests {
  func test_backup_portalManaged_willConfirm_whenALaterReadListsTheBackup() async throws {
    // given the first read-back is stale
    api.getClientResults = [
      .success(client(active: oldIds, portalManaged: true)),
      .success(client(active: oldIds, portalManaged: true)),
      .success(client(active: newIds, portalManaged: true))
    ]
    givenTheOldPairsAreDeleted()

    // and given
    _ = try await backup()

    // then
    XCTAssertEqual(storage.promotions, [newIds])
    XCTAssertEqual(storage.deletions, [oldIds])
  }

  func test_backup_portalManaged_willReadTheClientAgain_beforeReportingTheBackupAsNotConfirmed() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: true))]

    // and given
    _ = try? await backup()

    // then one read before the backup, then the read-back and two more
    XCTAssertEqual(api.getClientTraceIds.count, 4)
  }

  func test_completeBackup_willConfirm_whenALaterReadListsTheBackup() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let response = try await backup()
    api.getClientResults = [
      .success(client(active: oldIds, portalManaged: false)),
      .success(client(active: newIds, portalManaged: false))
    ]

    // and given
    try await XCTUnwrap(response.completeBackup)()

    // then
    XCTAssertEqual(storage.promotions, [newIds])
  }

  func test_backup_portalManaged_willResolve_whenRefreshingTheClientFailsAfterTheBackupCompleted() async throws {
    // given
    givenTheBackupCompletes(portalManaged: true)
    api.refreshClientError = URLError(.notConnectedToInternet)

    // and given
    let response = try await backup()

    // then
    XCTAssertEqual(response.shareIds, newIds)
    XCTAssertEqual(storage.promotions, [newIds])
    XCTAssertEqual(statuses.last, .done)
  }

  func test_backup_selfManaged_willReturnTheCipherText_whenRefreshingTheClientFails() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    api.refreshClientError = URLError(.notConnectedToInternet)

    // and given
    let response = try await backup()

    // then
    XCTAssertEqual(response.cipherText, "new-cipher-text")
    XCTAssertNotNil(response.completeBackup)
  }

  func test_completeBackup_willResolve_whenRefreshingTheClientFailsAfterTheBackupCompleted() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let response = try await backup()
    api.getClientResults = [.success(client(active: newIds, portalManaged: false))]
    api.refreshClientError = URLError(.notConnectedToInternet)

    // and given
    try await XCTUnwrap(response.completeBackup)()

    // then
    XCTAssertEqual(storage.promotions, [newIds])
  }
}

// MARK: - round 2: API lifetime, empty shares, per-curve eject, lagging reads

extension PortalMpcBackupReplacementTests {
  func test_completeBackup_willThrowClientInformationUnavailable_whenThePortalApiIsGone() async throws {
    // given a backup whose MPC instance no longer has its (weakly held) API
    var shortLivedApi: BackupReplacementApi? = BackupReplacementApi()
    shortLivedApi?.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    let mpc = PortalMpc(credentials: MockCredentials(), api: shortLivedApi!, keychain: keychain, mobile: mobile)
    mpc.registerBackupMethod(.iCloud, withStorage: storage)
    let response = try await mpc.backup(.iCloud)
    shortLivedApi = nil

    do {
      // and given
      try await XCTUnwrap(response.completeBackup)()
      XCTFail("Expected error not thrown when the API is gone.")
    } catch {
      // then nothing was completed, which must not read as success
      XCTAssertEqual(error as? MpcError, .clientInformationUnavailable)
      XCTAssertEqual(storage.promotions, [])
    }
  }

  func test_backup_willThrow_withoutWritingAKey_whenThereIsNoSigningShare() async throws {
    // given
    api.getClientResults = [.success(client(active: oldIds, portalManaged: false))]
    keychain.getSharesReturnValue = [:]

    do {
      // and given
      _ = try await backup()
      XCTFail("Expected error not thrown when there is no signing share.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .unexpectedErrorOnBackup("No signing share to back up."))
      XCTAssertEqual(storage.writes.count, 0)
    }
  }

  /// A client whose SECP256K1 wallet's active pair is `old-secp`, and whose ED25519 wallet has
  /// only `edPair` with `edStatus` for the method.
  func clientWithEd25519Pair(_ edPair: String, _ edStatus: PortalSharePairStatus) -> ClientResponse {
    ClientResponse.stub(
      environment: .stub(backupWithPortalEnabled: true),
      wallets: [
        .stub(id: "ed25519-wallet", backupSharePairs: [.stub(backupMethod: .iCloud, id: edPair, status: edStatus)], curve: .ED25519),
        .stub(id: "secp256k1-wallet", backupSharePairs: [.stub(backupMethod: .iCloud, id: "old-secp")], curve: .SECP256K1)
      ]
    )
  }

  func test_eject_willCheckOnlyTheSecp256k1Pair_whenNoEd25519ShareIsEjected() async throws {
    // given the ED25519 pair never completed, and there is no ED25519 organization share
    givenARecoverableBackup()
    api.getClientResults = [.success(clientWithEd25519Pair("new-ed", .incomplete))]
    api.prepareEjectReturnValue = "organization-share"
    storage.candidateKeys = [activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: ["new-ed", "old-secp"]))]

    // and given
    let privateKeys = try await mpc.eject(.iCloud)

    // then
    XCTAssertNotNil(privateKeys[.eip155])
    XCTAssertNil(privateKeys[.solana])
  }

  func test_eject_willCheckTheEd25519Pair_whenItsShareIsEjected() async throws {
    // given the ED25519 wallet lists a completed pair, so its organization share is used
    givenARecoverableBackup()
    api.getClientResults = [.success(clientWithEd25519Pair("old-ed", .completed))]
    api.prepareEjectReturnValue = "organization-share"
    storage.candidateKeys = [activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: ["new-ed", "old-secp"]))]

    do {
      // and given
      _ = try await mpc.eject(.iCloud)
      XCTFail("Expected error not thrown when the ejected ED25519 pair is not active.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .backupSharePairNotActive("new-ed"))
    }
  }

  func test_recover_willReadTheClientAgain_whenAFirstReadStillListsThePreviousBackup() async throws {
    // given the backup that just completed is not listed yet by the first read
    givenARecoverableBackup()
    api.getClientResults = [
      .success(client(active: oldIds, portalManaged: true)),
      .success(client(active: newIds, portalManaged: true))
    ]
    storage.candidateKeys = [activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: newIds))]

    // and given
    _ = try await mpc.recover(.iCloud)

    // then
    XCTAssertEqual(api.getClientTraceIds.count, 2)
  }
}

// MARK: - iCloud end to end

extension PortalMpcBackupReplacementTests {
  func test_iCloud_willRecoverThePreviousBackup_afterAnInterruptedReBackup_thenTheNewOneOnceItCompletes() async throws {
    // given a backup made by an earlier SDK version: its key is the unlabelled iCloud key
    let store = KeyValueStoreDouble()
    let encryption = KeyedEncryption()
    let iCloud = ICloudStorage(mobile: MobileSpy(), encryption: encryption, keyValueStore: store)
    mpc.registerBackupMethod(.iCloud, withStorage: iCloud)
    mobile.mobileFormatSharesReturnValue = "{\"data\":{\"SECP256K1\":{\"id\":\"backup-share-id\",\"share\":\"backup-share-data\"}}}"
    mobile.mobileRecoverSigningSecp256k1ReturnValue = try MockConstants.mockRotateResult
    api.client = client(active: oldIds, portalManaged: true)
    let legacyKey = "347847577"
    let previousKey = encryption.register(plaintext: plaintext(naming: oldIds), cipherText: "old-cipher-text")
    store.values[legacyKey] = previousKey
    api.cipherTexts["old-secp"] = "old-cipher-text"

    // and given a re-backup is interrupted after its key is stored and one pair's cipher text
    api.getClientResults = [.success(client(active: oldIds, portalManaged: true))]
    api.storeErrors["new-secp"] = URLError(.networkConnectionLost)
    _ = try? await backup()

    // then the previous backup's key is untouched and it is still the one recovered
    XCTAssertEqual(store.values[legacyKey], previousKey)
    XCTAssertNotNil(store.values["\(legacyKey).new-secp"])
    _ = try await mpc.recover(.iCloud)
    XCTAssertEqual(api.cipherTextReadIds.last, "old-secp")

    // and given a later backup completes
    api.storeErrors = [:]
    givenTheBackupCompletes(portalManaged: true)
    givenTheOldPairsAreDeleted()
    _ = try await backup()
    let newKey = try XCTUnwrap(store.values["\(legacyKey).new-secp"])

    // then earlier SDK versions read the new key, and recovery uses the new backup
    XCTAssertNotEqual(newKey, previousKey)
    XCTAssertEqual(store.values[legacyKey], newKey)
    api.getClientResults = [.success(client(active: newIds, portalManaged: true))]
    _ = try await mpc.recover(.iCloud)
    XCTAssertEqual(api.cipherTextReadIds.last, "new-secp")
  }
}

// MARK: - recovery key selection

extension PortalMpcBackupReplacementTests {
  var activeKey: String { String(repeating: "a", count: 64) }
  var pendingKey: String { String(repeating: "b", count: 64) }

  /// Decrypted backup shares in the iOS format, naming `ids` (ED25519 first).
  func plaintext(naming ids: [String]) -> String {
    func share(_ id: String) -> [String: Any] {
      let inner = try! JSONSerialization.data(withJSONObject: ["backupSharePairId": id, "share": "share-data"])
      return ["id": id, "share": String(data: inner, encoding: .utf8)!]
    }
    let data = try! JSONSerialization.data(withJSONObject: ["ED25519": share(ids[0]), "SECP256K1": share(ids[1])])
    return String(data: data, encoding: .utf8)!
  }

  func givenARecoverableBackup(portalManaged: Bool = true) {
    api.getClientResults = [.success(client(active: oldIds, portalManaged: portalManaged))]
    api.cipherTexts = ["old-secp": "old-cipher-text"]
    if portalManaged {
      // Only the active backup's cipher text decrypts, so a test fails if another one is read.
      storage.expectedCipherText = "old-cipher-text"
    }
    mobile.mobileFormatSharesReturnValue = "{\"data\":{\"SECP256K1\":{\"id\":\"backup-share-id\",\"share\":\"backup-share-data\"}}}"
    mobile.mobileRecoverSigningSecp256k1ReturnValue = (try? MockConstants.mockRotateResult) ?? ""
  }

  func test_recover_willUseTheActiveBackupsKey_evenWhenANewerPendingKeyIsStored() async throws {
    // given an interrupted re-backup stored its key, which the storage offers first
    givenARecoverableBackup()
    storage.candidateKeys = [pendingKey, activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: oldIds))]

    // and given
    _ = try await mpc.recover(.iCloud)

    // then
    XCTAssertEqual(storage.triedKeys, [pendingKey, activeKey])
    XCTAssertEqual(storage.readFirstMatchingKeyPairIds, [oldIds])
    let formattedPlaintext = try XCTUnwrap(mobile.mobileFormatSharesSharesJSONParam)
    XCTAssertEqual(Set(BackupSharePairs.decryptedBackupSharePairIds(formattedPlaintext)), Set(oldIds))
  }

  func test_recover_willFetchTheSecp256k1WalletsCipherText_whenItIsListedBeforeAnotherWallet() async throws {
    // given
    givenARecoverableBackup()
    api.getClientResults = [.success(ClientResponse.stub(
      environment: .stub(backupWithPortalEnabled: true),
      wallets: [
        .stub(id: "secp256k1-wallet", backupSharePairs: [.stub(backupMethod: .iCloud, id: "old-secp")], curve: .SECP256K1),
        .stub(id: "ed25519-wallet", backupSharePairs: [.stub(backupMethod: .iCloud, id: "old-ed")], curve: .ED25519)
      ]
    ))]
    storage.candidateKeys = [activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: oldIds))]

    // and given
    _ = try await mpc.recover(.iCloud)

    // then
    XCTAssertEqual(api.cipherTextReadIds, ["old-secp"])
  }

  func test_recover_willStop_atADecryptFailureThatIsNotAWrongKey() async throws {
    // given
    givenARecoverableBackup()
    storage.candidateKeys = ["not-hex", activeKey]
    let badRequest = PortalMpcError(PortalError(code: 0, id: "BAD_REQUEST", message: "Failed to hex decode key"))
    storage.decryptResults = ["not-hex": .failure(badRequest), activeKey: .success(plaintext(naming: oldIds))]

    do {
      // and given
      _ = try await mpc.recover(.iCloud)
      XCTFail("Expected error not thrown when a key fails for another reason than being wrong.")
    } catch {
      // then
      XCTAssertEqual(error as? PortalMpcError, badRequest)
      XCTAssertEqual(storage.triedKeys, ["not-hex"])
    }
  }

  func test_recover_willReportTheWrongKeyFailure_whenNoStoredKeyDecrypts() async throws {
    // given
    givenARecoverableBackup()
    storage.candidateKeys = [pendingKey]

    do {
      // and given
      _ = try await mpc.recover(.iCloud)
      XCTFail("Expected error not thrown when no stored key decrypts the backup.")
    } catch {
      // then
      XCTAssertEqual((error as? PortalMpcError)?.id, BackupSharePairs.decryptFailedErrorId)
      XCTAssertEqual(mobile.mobileRecoverSigningSecp256k1CallsCount, 0)
    }
  }

  func test_recover_willThrowFailedToGetBackupFromStorage_whenTheStorageOffersNoKey() async throws {
    // given
    givenARecoverableBackup()

    do {
      // and given
      _ = try await mpc.recover(.iCloud)
      XCTFail("Expected error not thrown when the storage offers no key.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .failedToGetBackupFromStorage)
    }
  }

  func test_recover_willRejectABackupWhosePairsNeverCompleted() async throws {
    // given a self-managed app supplies the cipher text of a backup that never completed
    givenARecoverableBackup(portalManaged: false)
    storage.candidateKeys = [pendingKey]
    storage.decryptResults = [pendingKey: .success(plaintext(naming: newIds))]

    do {
      // and given
      _ = try await mpc.recover(.iCloud, withCipherText: "pending-cipher-text")
      XCTFail("Expected error not thrown when the backup's pairs are not completed.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .backupSharePairNotActive("new-secp, new-ed"))
      XCTAssertEqual(mobile.mobileRecoverSigningSecp256k1CallsCount, 0)
    }
  }

  func test_recover_willRequireThePairOfEveryCurveToBeCompleted() async throws {
    // given
    givenARecoverableBackup()
    storage.candidateKeys = [activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: ["new-ed", "old-secp"]))]

    do {
      // and given
      _ = try await mpc.recover(.iCloud)
      XCTFail("Expected error not thrown when one curve's pair is not completed.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .backupSharePairNotActive("new-ed"))
    }
  }

  func test_recover_willLeavePasswordRecoveryUnchanged() async throws {
    // given a password backup whose pairs Portal does not list as completed
    givenARecoverableBackup(portalManaged: false)
    let passwordStorage = LabelledKeyStorage()
    passwordStorage.candidateKeys = ["user-password"]
    passwordStorage.decryptResults = ["user-password": .success(plaintext(naming: newIds))]
    mpc.registerBackupMethod(.Password, withStorage: passwordStorage)

    // and given
    _ = try await mpc.recover(.Password, withCipherText: "password-cipher-text")

    // then
    XCTAssertEqual(passwordStorage.readFirstMatchingKeyPairIds, [])
    XCTAssertEqual(passwordStorage.triedKeys, ["user-password"])
  }
}

// MARK: - eject

extension PortalMpcBackupReplacementTests {
  func test_eject_portalManaged_willRejectABackupWhosePairsAreNotActive() async throws {
    // given
    givenARecoverableBackup()
    api.prepareEjectReturnValue = "organization-share"
    storage.candidateKeys = [activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: newIds))]

    do {
      // and given
      _ = try await mpc.eject(.iCloud)
      XCTFail("Expected error not thrown when the backup's pairs are not active.")
    } catch {
      // then
      XCTAssertEqual(error as? MpcError, .backupSharePairNotActive("new-secp, new-ed"))
      XCTAssertEqual(api.cipherTextReadIds, ["old-secp"])
    }
  }

  func test_eject_selfManaged_willSkipThePairCheck() async throws {
    // given the app supplies the cipher text and organization share
    givenARecoverableBackup(portalManaged: false)
    storage.candidateKeys = [activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: newIds))]

    // and given
    let privateKeys = try await mpc.eject(.iCloud, withCipherText: "app-cipher-text", andOrganizationBackupShare: "organization-share")

    // then
    XCTAssertNotNil(privateKeys[.eip155])
  }
}

// MARK: - Portal-managed storage callback never fails a completed backup

extension PortalMpcBackupReplacementTests {
  /// Starts a recovery that holds the wallet lock until `gate` opens.
  func recoveryHoldingTheWalletLock(_ gate: Gate) async -> Task<[PortalNamespace: String?], Error> {
    storage.readGate = gate
    let recovery = Task { try await self.mpc.recover(.iCloud) }
    await gate.waitUntilEntered()
    return recovery
  }

  func test_completeBackup_portalManaged_willResolve_whileAnotherWalletOperationRuns() async throws {
    // given
    givenTheBackupCompletes(portalManaged: true)
    let response = try await backup()
    let completeBackup = try XCTUnwrap(response.completeBackup)

    // and given a recovery holds the wallet lock
    let gate = Gate()
    let recovery = await recoveryHoldingTheWalletLock(gate)

    // then
    try await completeBackup()

    gate.open()
    _ = try? await recovery.value
  }

  func test_completeBackup_portalManaged_willResolve_whenANewerBackupReplacedThePairs() async throws {
    // given
    givenTheBackupCompletes(portalManaged: true)
    let response = try await backup()
    api.getClientResults = [.success(client(active: ["newer-ed", "newer-secp"], portalManaged: true))]

    // then
    try await XCTUnwrap(response.completeBackup)()
  }

  func test_completeBackup_portalManaged_willFinishTheBackup_whenBackupCouldNotReadTheCompletionBack() async throws {
    // given the read-back after the cipher text was stored fails
    api.getClientResults = [
      .success(client(active: oldIds, portalManaged: true)),
      .failure(URLError(.notConnectedToInternet))
    ]
    givenTheOldPairsAreDeleted()
    let response = try await backup()
    XCTAssertEqual(storage.promotions, [])
    api.getClientResults = [.success(client(active: newIds, portalManaged: true))]

    // and given
    try await XCTUnwrap(response.completeBackup)()

    // then
    XCTAssertEqual(storage.promotions, [newIds])
    XCTAssertEqual(storage.deletions, [oldIds])
  }

  func test_completeBackup_portalManaged_willResolveWithoutCleanup_afterOneRead_whenPortalStillListsThePreviousBackup() async throws {
    // given
    api.getClientResults = [
      .success(client(active: oldIds, portalManaged: true)),
      .failure(URLError(.notConnectedToInternet))
    ]
    let response = try await backup()
    api.getClientResults = [.success(client(active: oldIds, portalManaged: true))]
    let readsAfterBackup = api.getClientTraceIds.count

    // and given
    try await XCTUnwrap(response.completeBackup)()

    // then
    XCTAssertEqual(api.getClientTraceIds.count, readsAfterBackup + 1)
    XCTAssertEqual(storage.promotions, [])
  }

  func test_completeBackup_portalManaged_willSkipTheCleanup_withoutThrowing_whileAnotherWalletOperationRuns() async throws {
    // given
    api.getClientResults = [
      .success(client(active: oldIds, portalManaged: true)),
      .failure(URLError(.notConnectedToInternet))
    ]
    let response = try await backup()
    let completeBackup = try XCTUnwrap(response.completeBackup)
    api.getClientResults = [.success(client(active: newIds, portalManaged: true))]

    // and given a recovery holds the wallet lock
    let gate = Gate()
    let recovery = await recoveryHoldingTheWalletLock(gate)

    // then
    try await completeBackup()
    XCTAssertEqual(storage.promotions, [])

    gate.open()
    _ = try? await recovery.value
  }
}

// MARK: - cancellation

extension PortalMpcBackupReplacementTests {
  var recoverSigningCallsCount: Int {
    mobile.mobileRecoverSigningCallsCount + mobile.mobileRecoverSigningEd25519CallsCount + mobile.mobileRecoverSigningSecp256k1CallsCount
  }

  func test_backup_portalManaged_willThrowACancellation_insteadOfBackupCompletionNotConfirmed() async throws {
    // given Portal keeps listing the previous backup
    api.getClientResults = [.success(client(active: oldIds, portalManaged: true))]
    let gate = Gate()
    api.storeGate = gate

    // and given the caller cancels while the cipher text is being stored
    let backup = Task { try await self.mpc.backup(.iCloud) { _ in } }
    await gate.waitUntilEntered()
    backup.cancel()
    gate.open()

    do {
      _ = try await backup.value
      XCTFail("Expected error not thrown when the backup was cancelled.")
    } catch {
      // then
      XCTAssertTrue(error is CancellationError, "Unexpected error: \(error)")
      XCTAssertEqual(storage.promotions, [])
    }
  }

  func test_recover_willStopBeforeRecoveringAnyShare_whenCancelledWhileTheStorageReadsTheKey() async throws {
    // given a storage that stops reading once its task is cancelled
    givenARecoverableBackup()
    storage.candidateKeys = [activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: oldIds))]
    storage.readChecksCancellation = true
    let gate = Gate()
    storage.readGate = gate

    // and given the caller cancels while the key is read
    let recovery = Task { try await self.mpc.recover(.iCloud) }
    await gate.waitUntilEntered()
    recovery.cancel()
    gate.open()

    do {
      _ = try await recovery.value
      XCTFail("Expected error not thrown when the recovery was cancelled.")
    } catch {
      // then
      XCTAssertTrue(error is CancellationError, "Unexpected error: \(error)")
      XCTAssertEqual(recoverSigningCallsCount, 0)
    }
  }

  func test_recover_willStopBeforeRecoveringAnyShare_whenCancelledWhileTheBackupIsDecrypted() async throws {
    // given a storage that does not check for cancellation
    givenARecoverableBackup()
    storage.candidateKeys = [activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: oldIds))]
    let gate = Gate()
    storage.readGate = gate

    // and given
    let recovery = Task { try await self.mpc.recover(.iCloud) }
    await gate.waitUntilEntered()
    recovery.cancel()
    gate.open()

    do {
      _ = try await recovery.value
      XCTFail("Expected error not thrown when the recovery was cancelled.")
    } catch {
      // then
      XCTAssertTrue(error is CancellationError, "Unexpected error: \(error)")
      XCTAssertEqual(recoverSigningCallsCount, 0)
    }
  }

  func test_recover_willThrowACancellation_insteadOfBackupSharePairNotActive() async throws {
    // given a backup whose pairs Portal does not list
    givenARecoverableBackup()
    storage.candidateKeys = [activeKey]
    storage.decryptResults = [activeKey: .success(plaintext(naming: newIds))]
    let gate = Gate()
    storage.readGate = gate

    // and given the caller cancels while the key is read
    let recovery = Task { try await self.mpc.recover(.iCloud) }
    await gate.waitUntilEntered()
    recovery.cancel()
    gate.open()

    do {
      _ = try await recovery.value
      XCTFail("Expected error not thrown when the recovery was cancelled.")
    } catch {
      // then
      XCTAssertTrue(error is CancellationError, "Unexpected error: \(error)")
    }
  }
}

// MARK: - Test doubles

/// A one-shot gate a test opens once the code under test is waiting on it. Once opened, it lets
/// every later caller through.
final class Gate: @unchecked Sendable {
  private var continuation: CheckedContinuation<Void, Never>?
  private var enteredContinuation: CheckedContinuation<Void, Never>?
  private var entered = false
  private var opened = false
  private let lock = NSLock()

  func wait() async {
    await withCheckedContinuation { continuation in
      lock.lock()
      if opened {
        lock.unlock()
        continuation.resume()
        return
      }
      self.continuation = continuation
      entered = true
      let enteredContinuation = self.enteredContinuation
      self.enteredContinuation = nil
      lock.unlock()
      enteredContinuation?.resume()
    }
  }

  func waitUntilEntered() async {
    await withCheckedContinuation { continuation in
      lock.lock()
      if entered {
        lock.unlock()
        continuation.resume()
      } else {
        enteredContinuation = continuation
        lock.unlock()
      }
    }
  }

  func open() {
    lock.lock()
    opened = true
    let continuation = self.continuation
    self.continuation = nil
    lock.unlock()
    continuation?.resume()
  }
}

/// An in-memory iCloud key-value store.
final class KeyValueStoreDouble: PortalKeyValueStoreProtocol {
  var values: [String: String] = [:]

  func delete(_ key: String) -> Bool {
    values[key] = nil
    return true
  }

  func read(_ key: String) -> String {
    values[key] ?? ""
  }

  func write(_ key: String, value: String) -> Bool {
    values[key] = value
    return true
  }
}

/// Encrypts with a fresh hex key each time, and decrypts a cipher text only with its own key.
final class KeyedEncryption: PortalEncryptionProtocol {
  private var entries: [String: (key: String, plaintext: String)] = [:]
  private var counter = 0

  /// Records a cipher text made earlier and returns its key.
  func register(plaintext: String, cipherText: String) -> String {
    counter += 1
    let key = String(repeating: String(counter, radix: 16), count: 64)
    entries[cipherText] = (key, plaintext)
    return key
  }

  func encrypt(_ value: String) async throws -> EncryptData {
    let cipherText = "cipher-\(counter + 1)"
    let key = register(plaintext: value, cipherText: cipherText)
    return EncryptData(key: key, cipherText: cipherText)
  }

  func decrypt(_ value: String, withPrivateKey key: String) async throws -> String {
    guard let entry = entries[value], entry.key == key else {
      throw PortalMpcError(PortalError(code: 0, id: BackupSharePairs.decryptFailedErrorId, message: "Failed to decrypt"))
    }
    return entry.plaintext
  }

  func decrypt(_: String, withPassword _: String) async throws -> String {
    throw MpcError.unexpectedErrorOnDecrypt("Not supported")
  }

  func encrypt(_: String, withPassword _: String) async throws -> String {
    throw MpcError.unexpectedErrorOnEncrypt("Not supported")
  }
}

/// A Portal API whose client reads, cipher-text reads and stores, and completion requests are
/// scripted per test.
final class BackupReplacementApi: PortalApiMock {
  /// Successive `getClient` results; the last one repeats.
  var getClientResults: [Swift.Result<ClientResponse, Error>] = []
  private(set) var getClientTraceIds: [String?] = []

  var cipherTexts: [String: String] = [:]
  var cipherTextReadErrors: [String: Error] = [:]
  private(set) var cipherTextReadTraceIds: [String?] = []

  var storeErrors: [String: Error] = [:]
  /// Stores the cipher text even when the request then fails, like a lost response.
  var commitDespiteStoreError = false
  private(set) var storeAttempts: [String] = []
  private(set) var storedCipherTextIds: [String] = []

  var updateShareStatusError: Error?
  var updateShareStatusGate: Gate?
  /// When set, storing a cipher text waits on it first.
  var storeGate: Gate?
  var refreshClientError: Error?

  override func refreshClient(traceId: String?) async throws {
    try await super.refreshClient(traceId: traceId)
    if let refreshClientError {
      throw refreshClientError
    }
  }

  private(set) var updateShareStatusCalls: [(status: SharePairUpdateStatus, ids: [String])] = []

  override func getClient(traceId: String?) async throws -> ClientResponse {
    getClientTraceIds.append(traceId)
    guard let next = getClientResults.first else {
      return ClientResponse.stub()
    }
    if getClientResults.count > 1 {
      getClientResults.removeFirst()
    }
    return try next.get()
  }

  private(set) var cipherTextReadIds: [String] = []

  override func getClientCipherText(_ backupSharePairId: String, traceId: String?) async throws -> String {
    cipherTextReadIds.append(backupSharePairId)
    cipherTextReadTraceIds.append(traceId)
    if let error = cipherTextReadErrors[backupSharePairId] {
      throw error
    }
    return cipherTexts[backupSharePairId] ?? ""
  }

  override func storeClientCipherText(_ backupSharePairId: String, cipherText: String, traceId _: String?) async throws -> Bool {
    await storeGate?.wait()
    storeAttempts.append(backupSharePairId)
    if let error = storeErrors[backupSharePairId] {
      if commitDespiteStoreError {
        cipherTexts[backupSharePairId] = cipherText
      }
      throw error
    }
    cipherTexts[backupSharePairId] = cipherText
    storedCipherTextIds.append(backupSharePairId)
    return true
  }

  override func updateShareStatus(_ type: PortalSharePairType, status: SharePairUpdateStatus, sharePairIds: [String], traceId: String?) async throws {
    try await super.updateShareStatus(type, status: status, sharePairIds: sharePairIds, traceId: traceId)
    updateShareStatusCalls.append((status, sharePairIds))
    if status == .STORED_CLIENT_BACKUP_SHARE {
      await updateShareStatusGate?.wait()
      if let error = updateShareStatusError {
        throw error
      }
    }
  }
}

/// A storage that records labelled writes, promotions and deletions.
final class LabelledKeyStorage: PortalStorage {
  /// Held weakly, like the SDK's storages.
  weak var api: PortalApiProtocol?
  var encryption: PortalEncryptionProtocol = MockPortalEncryption()

  var writeError: Error?
  private(set) var writes: [(value: String, backupSharePairIds: [String])] = []
  private(set) var promotions: [[String]] = []
  private(set) var deletions: [[String]] = []

  /// Keys `readFirstMatchingKey` offers, in order.
  var candidateKeys: [String] = []
  /// The plaintext each key decrypts to, or the error it fails with.
  var decryptResults: [String: Swift.Result<String, Error>] = [:]
  private(set) var readFirstMatchingKeyPairIds: [[String]] = []
  private(set) var triedKeys: [String] = []

  /// When set, any other cipher text fails to decrypt, like a cipher text of another backup.
  var expectedCipherText: String?

  /// When set, `readFirstMatchingKey` waits on it first.
  var readGate: Gate?
  /// Whether `readFirstMatchingKey` then stops when its task is cancelled, like a storage that
  /// reads over the network.
  var readChecksCancellation = false

  func decrypt(_ cipherText: String, withKey key: String) async throws -> String {
    triedKeys.append(key)
    if let expectedCipherText, cipherText != expectedCipherText {
      throw PortalMpcError(PortalError(code: 0, id: BackupSharePairs.decryptFailedErrorId, message: "Failed to decrypt"))
    }
    guard let result = decryptResults[key] else {
      throw PortalMpcError(PortalError(code: 0, id: BackupSharePairs.decryptFailedErrorId, message: "Failed to decrypt"))
    }
    return try result.get()
  }

  func delete() async throws -> Bool { true }

  func encrypt(_: String) async throws -> EncryptData {
    EncryptData(key: "new-key", cipherText: "new-cipher-text")
  }

  func read() async throws -> String {
    candidateKeys.first ?? ""
  }

  func validateOperations() async throws -> Bool { true }

  func write(_ value: String) async throws -> Bool {
    try await write(value, backupSharePairIds: [])
  }

  func write(_ value: String, backupSharePairIds: [String]) async throws -> Bool {
    if let writeError {
      throw writeError
    }
    writes.append((value, backupSharePairIds))
    return true
  }

  func readFirstMatchingKey(
    backupSharePairIds: [String],
    matches: (String) async throws -> Bool
  ) async throws -> String? {
    readFirstMatchingKeyPairIds.append(backupSharePairIds)
    await readGate?.wait()
    if readChecksCancellation {
      try Task.checkCancellation()
    }
    for key in candidateKeys where try await matches(key) {
      return key
    }
    return nil
  }

  func promoteBackupKey(backupSharePairIds: [String]) async throws {
    promotions.append(backupSharePairIds)
  }

  func deleteBackupKeys(backupSharePairIds: [String]) async throws {
    deletions.append(backupSharePairIds)
  }
}
