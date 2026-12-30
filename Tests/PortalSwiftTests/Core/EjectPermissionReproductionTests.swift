//
//  EjectPermissionReproductionTests.swift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

import Foundation
@testable import PortalSwift
import XCTest

/// Reproduces a failed eject using up the custodian's eject permission, which stops the app from
/// falling back to another backup method.
///
/// With Portal-managed backups, eject gets each wallet's organization share from
/// `POST /api/v3/clients/me/wallets/{walletId}/prepare-eject`. connect-api returns the share and
/// clears the wallet's eject permission in the same request. A second call gets
/// 400 "Wallet is not ejectable. Permission denied." until the custodian enables eject again
/// (connect-api `main` 32ab5cb9c, `src/controllers/api/v3/clients/wallet/index.ts`,
/// `deprecated_getCustodianBackupShare`).
///
/// These tests run the real `PortalMpc`, `PortalApi` and `PortalRequests` against a fake connect-api
/// that follows that rule, served through `MockURLProtocol`. The custodian enables eject once. The
/// app tries the Passkey backup first, and the read fails because the passkey is not on this
/// device. The app then falls back to the Google Drive backup.
///
/// - If eject calls `prepare-eject` before it reads the backup, the failed Passkey attempt has
///   already used up the permission, and the Google Drive retry gets the 400.
/// - If eject reads and decrypts the backup first, the failed attempt never calls `prepare-eject`,
///   and the retry succeeds.
final class EjectPermissionReproductionTests: XCTestCase {
  private static let secp256k1WalletId = "secp256k1-wallet"
  private static let ed25519WalletId = "ed25519-wallet"

  // `PortalMpc` holds `api` and `keychain` weakly, so the test keeps them alive.
  private var connectApi: FakeConnectApi!
  private var api: PortalApi!
  private var keychain: MockPortalKeychain!
  private var passkeyStorage: PortalStorageMock!
  private var gDriveStorage: PortalStorageMock!
  private var mpc: PortalMpc!

  override func setUpWithError() throws {
    MockURLProtocol.reset()
    let connectApi = FakeConnectApi(client: Self.makeClient())
    MockURLProtocol.handler = { request in try connectApi.respond(to: request) }
    // The custodian enables eject for both wallets, once, before the app ejects.
    connectApi.enableEject(walletIds: [Self.secp256k1WalletId, Self.ed25519WalletId])
    self.connectApi = connectApi

    api = PortalApi(
      credentials: MockConstants.mockCredentials,
      apiHost: MockConstants.mockHost,
      requests: PortalRequests(urlSession: MockURLProtocol.makeSession())
    )
    keychain = MockPortalKeychain()

    // The passkey is not on this device, so reading the Passkey backup's key fails.
    passkeyStorage = PortalStorageMock()
    passkeyStorage.readError = PasskeyNotOnThisDevice()

    // The Google Drive backup reads and decrypts.
    gDriveStorage = PortalStorageMock()
    gDriveStorage.readReturnValue = "google-drive-backup-key"
    gDriveStorage.decryptReturnValue = UnitTestMockConstants.decodedShare

    mpc = PortalMpc(
      credentials: MockConstants.mockCredentials,
      api: api,
      keychain: keychain,
      mobile: MockMobileWrapper()
    )
    mpc.registerBackupMethod(.Passkey, withStorage: passkeyStorage)
    mpc.registerBackupMethod(.GoogleDrive, withStorage: gDriveStorage)
  }

  override func tearDownWithError() throws {
    MockURLProtocol.reset()
    mpc = nil
    gDriveStorage = nil
    passkeyStorage = nil
    keychain = nil
    api = nil
    connectApi = nil
  }

  // MARK: - Reproduction

  func test_afterAFailedPasskeyEject_aGoogleDriveEject_succeeds_withoutTheCustodianEnablingEjectAgain() async throws {
    // given: the Passkey attempt fails, because the passkey is not on this device
    await XCTAssertThrowsAsync(try await self.mpc.eject(.Passkey)) { error in
      XCTAssertTrue(error is PasskeyNotOnThisDevice, "The Passkey attempt fails on the read: \(error)")
    }

    // when: the app falls back to the Google Drive backup
    do {
      let privateKeys = try await mpc.eject(.GoogleDrive)

      // then
      XCTAssertNotNil(privateKeys[.eip155])
      XCTAssertNotNil(privateKeys[.solana])
    } catch {
      XCTFail("""
      The Google Drive retry failed: \(error)
      Requests to connect-api, in order:
      \(connectApi.requestLog)
      """)
    }
  }

  func test_aFailedPasskeyRead_leavesBothWalletsEjectable() async throws {
    // when: the Passkey attempt fails, because the passkey is not on this device
    await XCTAssertThrowsAsync(try await self.mpc.eject(.Passkey))

    // then: the custodian's permission is still there for the next attempt
    XCTAssertEqual(
      connectApi.ejectableWalletIds,
      [Self.secp256k1WalletId, Self.ed25519WalletId],
      """
      The failed Passkey attempt used up the eject permission. Requests to connect-api, in order:
      \(connectApi.requestLog)
      """
    )
  }

  // MARK: - Control

  /// Today's workaround, which also shows the fake is not rigged: once the custodian enables eject
  /// again, the Google Drive retry succeeds whichever order eject uses.
  func test_control_whenTheCustodianEnablesEjectAgain_theGoogleDriveRetrySucceeds() async throws {
    // given
    await XCTAssertThrowsAsync(try await self.mpc.eject(.Passkey))
    connectApi.enableEject(walletIds: [Self.secp256k1WalletId, Self.ed25519WalletId])

    // when
    let privateKeys = try await mpc.eject(.GoogleDrive)

    // then
    XCTAssertNotNil(privateKeys[.eip155])
    XCTAssertNotNil(privateKeys[.solana])
  }

  // MARK: - Helpers

  /// A Portal-managed client whose wallets are backed up with Passkey and with Google Drive. The
  /// Google Drive pairs carry the ids inside `UnitTestMockConstants.decodedShare`, the backup the
  /// Google Drive storage decrypts, so eject accepts it as the active backup.
  private static func makeClient() -> ClientResponse {
    ClientResponse.stub(
      environment: .stub(backupWithPortalEnabled: true),
      wallets: [
        .stub(
          id: secp256k1WalletId,
          backupSharePairs: [
            .stub(backupMethod: .Passkey, id: "secp256k1-passkey-pair"),
            .stub(backupMethod: .GoogleDrive, id: "cm0piz4i7000216y1ap8rggcb")
          ],
          curve: .SECP256K1
        ),
        .stub(
          id: ed25519WalletId,
          backupSharePairs: [
            .stub(backupMethod: .Passkey, id: "ed25519-passkey-pair"),
            .stub(backupMethod: .GoogleDrive, id: "cm0piz2ln000917zs8kkn5ery")
          ],
          curve: .ED25519
        )
      ]
    )
  }
}

// MARK: - Fake connect-api

/// Answers the connect-api routes eject calls, and follows connect-api's eject-permission rule:
/// `prepare-eject` returns a wallet's organization share once and clears the wallet's permission,
/// and then answers 400 until the custodian enables eject again. Any other route answers 404, so
/// an unexpected request shows up in the failure message instead of passing silently.
///
/// `MockURLProtocol` calls in from URLSession's threads, so the state is lock-guarded.
private final class FakeConnectApi {
  private static let notEjectableBody = #"{"error":"Wallet is not ejectable. Permission denied."}"#

  private let client: ClientResponse
  private let lock = NSLock()
  private var _ejectableWalletIds: Set<String> = []
  private var _requests: [String] = []

  init(client: ClientResponse) {
    self.client = client
  }

  /// The wallets whose eject permission is still there.
  var ejectableWalletIds: Set<String> {
    lock.lock()
    defer { lock.unlock() }
    return _ejectableWalletIds
  }

  /// Every request so far, one per line, as "METHOD path → status".
  var requestLog: String {
    lock.lock()
    defer { lock.unlock() }
    return _requests.joined(separator: "\n")
  }

  /// What the custodian's `PATCH /api/v3/custodians/me/clients/{clientId}/enable-eject` does.
  func enableEject(walletIds: Set<String>) {
    lock.lock()
    defer { lock.unlock() }
    _ejectableWalletIds.formUnion(walletIds)
  }

  func respond(to request: URLRequest) throws -> (HTTPURLResponse, Data) {
    guard let url = request.url else {
      throw URLError(.badURL)
    }
    let method = request.httpMethod ?? "GET"
    let (status, body) = try self.route(method, url.path)
    self.record("\(method) \(url.path) → \(status)")

    guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) else {
      throw URLError(.badServerResponse)
    }
    return (response, body)
  }

  private func route(_ method: String, _ path: String) throws -> (Int, Data) {
    if method == "GET", path == "/api/v3/clients/me" {
      return try (200, JSONEncoder().encode(self.client))
    }
    if method == "GET", let pairId = Self.segment(of: path, between: "/api/v3/clients/me/backup-share-pairs/", and: "/cipher-text") {
      return (200, Self.json(["cipherText": "cipher-text-of-\(pairId)"]))
    }
    if method == "POST", let walletId = Self.segment(of: path, between: "/api/v3/clients/me/wallets/", and: "/prepare-eject") {
      return self.prepareEject(walletId)
    }
    if method == "POST", path == "/api/v3/clients/me/eject" {
      return (200, Data("{}".utf8))
    }
    return (404, Self.json(["error": "The fake connect-api has no route for \(method) \(path)."]))
  }

  /// connect-api checks the permission, returns the share and clears the permission.
  private func prepareEject(_ walletId: String) -> (Int, Data) {
    lock.lock()
    defer { lock.unlock() }
    guard self._ejectableWalletIds.remove(walletId) != nil else {
      return (400, Data(Self.notEjectableBody.utf8))
    }
    return (200, Self.json(["share": "organization-share-of-\(walletId)"]))
  }

  private func record(_ line: String) {
    lock.lock()
    defer { lock.unlock() }
    _requests.append(line)
  }

  /// The single path segment between `prefix` and `suffix`, or nil when `path` is not that route.
  private static func segment(of path: String, between prefix: String, and suffix: String) -> String? {
    guard path.hasPrefix(prefix), path.hasSuffix(suffix), path.count > prefix.count + suffix.count else {
      return nil
    }
    let segment = String(path.dropFirst(prefix.count).dropLast(suffix.count))
    return segment.contains("/") ? nil : segment
  }

  private static func json(_ object: [String: String]) -> Data {
    (try? JSONEncoder().encode(object)) ?? Data()
  }
}

private struct PasskeyNotOnThisDevice: Error {}
