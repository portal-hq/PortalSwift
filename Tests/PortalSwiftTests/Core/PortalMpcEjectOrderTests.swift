//
//  PortalMpcEjectOrderTests.swift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

@testable import PortalSwift
import XCTest

/// Eject reads and decrypts the backup before it asks Portal for the organization share.
/// `prepareEject` uses up the custodian's eject permission when it returns the share, so a read
/// that failed after it would leave the user unable to retry with another backup method until the
/// custodian enabled eject again.
final class PortalMpcEjectOrderTests: XCTestCase {
  // `PortalMpc` holds `api` and `keychain` weakly, so the test keeps them alive.
  private var events: EjectEvents!
  private var api: PermissionConsumingApi!
  private var keychain: MockPortalKeychain!
  private var passkeyStorage: RecordingStorage!
  private var gDriveStorage: RecordingStorage!
  private var mpc: PortalMpc!

  override func setUpWithError() throws {
    events = EjectEvents()
    api = PermissionConsumingApi(events: events)
    api.client = makeClient(backupWithPortalEnabled: true)
    keychain = MockPortalKeychain()
    passkeyStorage = RecordingStorage(name: "passkey", events: events)
    gDriveStorage = RecordingStorage(name: "gdrive", events: events)
    mpc = PortalMpc(
      credentials: MockConstants.mockCredentials,
      api: api,
      keychain: keychain,
      mobile: MockMobileWrapper()
    )
    mpc.backupCompletionReadBackDelays = [0]
    mpc.registerBackupMethod(.Passkey, withStorage: passkeyStorage)
    mpc.registerBackupMethod(.GoogleDrive, withStorage: gDriveStorage)
  }

  override func tearDownWithError() throws {
    mpc = nil
    gDriveStorage = nil
    passkeyStorage = nil
    keychain = nil
    api = nil
    events = nil
  }

  // MARK: - Order

  func test_eject_readsAndDecryptsTheBackup_beforeItAsksPortalForTheOrganizationShare() async throws {
    // when
    let privateKeys = try await mpc.eject(.GoogleDrive)

    // then
    XCTAssertNotNil(privateKeys[.eip155])
    XCTAssertEqual(events.log, [
      "getClientCipherText secp256k1-gdrive",
      "read gdrive",
      "decrypt gdrive",
      "prepareEject secp256k1-wallet",
      "prepareEject ed25519-wallet",
      "eject"
    ])
  }

  // MARK: - A failed read leaves the eject permission in place

  func test_eject_whenTheReadFails_doesNotAskPortalForTheOrganizationShare() async throws {
    // given: no passkey on this device
    passkeyStorage.readError = PasskeyNotOnThisDevice()

    // when
    await XCTAssertThrowsAsync(try await self.mpc.eject(.Passkey)) { error in
      XCTAssertTrue(error is PasskeyNotOnThisDevice, "The read error comes out unchanged: \(error)")
    }

    // then
    XCTAssertEqual(api.prepareEjectCallsCount, 0)
    XCTAssertEqual(api.ejectableWalletIds, ["secp256k1-wallet", "ed25519-wallet"])
  }

  func test_eject_whenDecryptFails_doesNotAskPortalForTheOrganizationShare() async throws {
    // given: a key that does not decrypt the backup, such as a wrong password
    passkeyStorage.decryptError = WrongKey()

    // when
    await XCTAssertThrowsAsync(try await self.mpc.eject(.Passkey)) { error in
      XCTAssertTrue(error is WrongKey, "The decrypt error comes out unchanged: \(error)")
    }

    // then
    XCTAssertEqual(api.prepareEjectCallsCount, 0)
    XCTAssertEqual(api.ejectableWalletIds, ["secp256k1-wallet", "ed25519-wallet"])
  }

  // MARK: - A backup that isn't the active one leaves the eject permission in place

  func test_eject_whenTheBackupIsNotTheActiveOne_doesNotAskPortalForTheOrganizationShare() async throws {
    // given: the stored backup never completed
    gDriveStorage.decryptReturnValue = RecordingStorage.backupShares(secp256k1: "pending-secp256k1", ed25519: "pending-ed25519")

    // when
    await XCTAssertThrowsAsync(try await self.mpc.eject(.GoogleDrive)) { error in
      XCTAssertEqual(error as? MpcError, .backupSharePairNotActive("pending-secp256k1, pending-ed25519"))
    }

    // then
    XCTAssertEqual(api.prepareEjectCallsCount, 0)
    XCTAssertEqual(api.ejectableWalletIds, ["secp256k1-wallet", "ed25519-wallet"])
  }

  func test_eject_whenOnlyTheSolanaPairIsNotActive_doesNotAskPortalForTheOrganizationShare() async throws {
    // given
    gDriveStorage.decryptReturnValue = RecordingStorage.backupShares(secp256k1: "secp256k1-gdrive", ed25519: "pending-ed25519")

    // when
    await XCTAssertThrowsAsync(try await self.mpc.eject(.GoogleDrive)) { error in
      XCTAssertEqual(error as? MpcError, .backupSharePairNotActive("pending-ed25519"))
    }

    // then
    XCTAssertEqual(api.prepareEjectCallsCount, 0)
    XCTAssertEqual(api.ejectableWalletIds, ["secp256k1-wallet", "ed25519-wallet"])
  }

  // MARK: - A wallet the custodian didn't enable

  func test_eject_whenOnlyTheEthereumWalletIsEjectable_ejectsOnlyTheEthereumWallet() async throws {
    // given
    api.ejectableWalletIds = ["secp256k1-wallet"]

    // when
    let privateKeys = try await mpc.eject(.GoogleDrive)

    // then
    XCTAssertNotNil(privateKeys[.eip155])
    XCTAssertNil(privateKeys[.solana])
  }

  // MARK: - Falling back to another backup method

  func test_eject_afterAFailedPasskeyRead_canRetryWithGoogleDrive_withoutTheCustodianEnablingEjectAgain() async throws {
    // given: the passkey attempt fails, because there is no passkey on this device
    passkeyStorage.readError = PasskeyNotOnThisDevice()
    await XCTAssertThrowsAsync(try await self.mpc.eject(.Passkey))

    // when: the app falls back to the Google Drive backup
    let privateKeys = try await mpc.eject(.GoogleDrive)

    // then: the retry gets the organization shares, because the failed attempt never asked for them
    XCTAssertNotNil(privateKeys[.eip155])
    XCTAssertNotNil(privateKeys[.solana])
    XCTAssertEqual(api.prepareEjectCallsCount, 2, "One call per wallet, both from the Google Drive attempt.")
  }

  // MARK: - Self-managed backups (no `prepareEject`)

  func test_eject_withSelfManagedBackups_andNoOrganizationShare_throwsBeforeReadingTheBackup() async throws {
    // given
    api.client = makeClient(backupWithPortalEnabled: false)

    // when
    await XCTAssertThrowsAsync(try await self.mpc.eject(.GoogleDrive, withCipherText: "app-cipher-text")) { error in
      XCTAssertEqual(error as? MpcError, MpcError.noOrganizationShareFound("No organization share found for Ethereum wallet."))
    }

    // then
    XCTAssertEqual(events.log, [])
  }

  func test_eject_withSelfManagedBackups_usesTheSharesTheAppPassed_withoutPrepareEject() async throws {
    // given
    api.client = makeClient(backupWithPortalEnabled: false)

    // when
    let privateKeys = try await mpc.eject(
      .GoogleDrive,
      withCipherText: "app-cipher-text",
      andOrganizationBackupShare: "app-organization-share",
      andOrganizationSolanaBackupShare: "app-organization-solana-share"
    )

    // then
    XCTAssertNotNil(privateKeys[.eip155])
    XCTAssertEqual(events.log, ["read gdrive", "decrypt gdrive", "eject"])
  }

  // MARK: - Helpers

  private func makeClient(backupWithPortalEnabled: Bool) -> ClientResponse {
    ClientResponse.stub(
      environment: .stub(backupWithPortalEnabled: backupWithPortalEnabled),
      wallets: [
        .stub(
          id: "ed25519-wallet",
          backupSharePairs: [.stub(backupMethod: .Passkey, id: "ed25519-passkey"), .stub(backupMethod: .GoogleDrive, id: "ed25519-gdrive")],
          curve: .ED25519
        ),
        .stub(
          id: "secp256k1-wallet",
          backupSharePairs: [.stub(backupMethod: .Passkey, id: "secp256k1-passkey"), .stub(backupMethod: .GoogleDrive, id: "secp256k1-gdrive")],
          curve: .SECP256K1
        )
      ]
    )
  }
}

// MARK: - Test doubles

/// The calls an eject makes, in order.
private final class EjectEvents {
  var log: [String] = []
}

/// Stands in for connect-api's `prepare-eject`: it returns a wallet's organization share once, then
/// refuses, the way the server clears the wallet's eject permission when it returns the share.
private final class PermissionConsumingApi: PortalApiMock {
  private let events: EjectEvents
  var ejectableWalletIds: Set<String> = ["secp256k1-wallet", "ed25519-wallet"]

  init(events: EjectEvents) {
    self.events = events
    super.init()
  }

  override func getClientCipherText(_ backupSharePairId: String, traceId: String?) async throws -> String {
    self.events.log.append("getClientCipherText \(backupSharePairId)")
    return try await super.getClientCipherText(backupSharePairId, traceId: traceId)
  }

  override func prepareEject(_ walletId: String, _ backupMethod: BackupMethods, traceId: String?) async throws -> String {
    self.events.log.append("prepareEject \(walletId)")
    _ = try await super.prepareEject(walletId, backupMethod, traceId: traceId)
    guard self.ejectableWalletIds.remove(walletId) != nil else {
      throw WalletNotEjectable(walletId: walletId)
    }
    return "organization-share-\(walletId)"
  }

  override func eject(traceId: String?) async throws -> String {
    self.events.log.append("eject")
    return try await super.eject(traceId: traceId)
  }
}

/// A backup storage that records its reads and decrypts. Its backup is the active one of `name`.
private final class RecordingStorage: PortalStorageMock {
  private let name: String
  private let events: EjectEvents

  init(name: String, events: EjectEvents) {
    self.name = name
    self.events = events
    super.init()
    self.decryptReturnValue = Self.backupShares(secp256k1: "secp256k1-\(name)", ed25519: "ed25519-\(name)")
  }

  /// Decrypted backup shares that name these backup share pairs.
  static func backupShares(secp256k1: String, ed25519: String) -> String {
    """
    {
      "SECP256K1": { "id": "\(secp256k1)", "share": { "backupSharePairId": "\(secp256k1)" } },
      "ED25519": { "id": "\(ed25519)", "share": { "backupSharePairId": "\(ed25519)" } }
    }
    """
  }

  override func read() async throws -> String {
    self.events.log.append("read \(self.name)")
    return try await super.read()
  }

  override func decrypt(_ value: String, withKey key: String) async throws -> String {
    self.events.log.append("decrypt \(self.name)")
    return try await super.decrypt(value, withKey: key)
  }
}

private struct PasskeyNotOnThisDevice: Error {}
private struct WrongKey: Error {}

/// What connect-api answers with a 400 ("Wallet is not ejectable. Permission denied.").
private struct WalletNotEjectable: Error {
  let walletId: String
}
