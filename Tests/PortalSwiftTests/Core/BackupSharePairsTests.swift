//
//  BackupSharePairsTests.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

@testable import PortalSwift
import XCTest

final class BackupSharePairsTests: XCTestCase {
  private func client(_ wallets: [ClientResponseWallet]) -> ClientResponse {
    ClientResponse.stub(wallets: wallets)
  }

  private func wallet(
    id: String,
    curve: PortalCurve,
    pairs: [ClientResponseBackupSharePair]
  ) -> ClientResponseWallet {
    ClientResponseWallet.stub(id: id, backupSharePairs: pairs, curve: curve)
  }

  private func pair(_ id: String, _ method: BackupMethods = .GoogleDrive, _ status: PortalSharePairStatus = .completed) -> ClientResponseBackupSharePair {
    ClientResponseBackupSharePair.stub(backupMethod: method, id: id, status: status)
  }

  private func json(_ object: Any) -> String {
    let data = try! JSONSerialization.data(withJSONObject: object)
    return String(data: data, encoding: .utf8)!
  }
}

// MARK: - activeBackupSharePairIds tests

extension BackupSharePairsTests {
  func test_activeBackupSharePairIds_willReturnTheCompletedPairsForTheMethod_acrossWallets() {
    // given
    let client = client([
      wallet(id: "w-ed", curve: .ED25519, pairs: [pair("ed-drive"), pair("ed-icloud", .iCloud)]),
      wallet(id: "w-secp", curve: .SECP256K1, pairs: [pair("secp-drive"), pair("secp-pending", .GoogleDrive, .incomplete)])
    ])

    // then
    XCTAssertEqual(BackupSharePairs.activeBackupSharePairIds(in: client, for: .GoogleDrive), ["ed-drive", "secp-drive"])
  }

  func test_activeBackupSharePairIds_willReturnNothing_whenTheClientHasNoWallets() {
    XCTAssertEqual(BackupSharePairs.activeBackupSharePairIds(in: client([]), for: .GoogleDrive), [])
  }

  func test_completedBackupSharePairIds_willReturnTheCompletedPairsOfEveryMethod() {
    // given
    let client = client([
      wallet(id: "w-secp", curve: .SECP256K1, pairs: [pair("drive"), pair("icloud", .iCloud), pair("pending", .Passkey, .incomplete)])
    ])

    // then
    XCTAssertEqual(BackupSharePairs.completedBackupSharePairIds(in: client), ["drive", "icloud"])
  }
}

// MARK: - activeCipherTextBackupSharePair tests

extension BackupSharePairsTests {
  func test_activeCipherTextBackupSharePair_willPreferTheSecp256k1Wallet_whenAnotherWalletIsListedFirst() {
    // given
    let client = client([
      wallet(id: "w-ed", curve: .ED25519, pairs: [pair("ed-drive")]),
      wallet(id: "w-secp", curve: .SECP256K1, pairs: [pair("secp-drive")])
    ])

    // then
    XCTAssertEqual(
      BackupSharePairs.activeCipherTextBackupSharePair(in: client, for: .GoogleDrive),
      ActiveBackupSharePair(id: "secp-drive", walletId: "w-secp", curve: .SECP256K1)
    )
  }

  func test_activeCipherTextBackupSharePair_willFallBackToAnotherWallet_whenTheSecp256k1WalletHasNoCompletedPair() {
    // given
    let client = client([
      wallet(id: "w-secp", curve: .SECP256K1, pairs: [pair("secp-pending", .GoogleDrive, .incomplete)]),
      wallet(id: "w-ed", curve: .ED25519, pairs: [pair("ed-drive")])
    ])

    // then
    XCTAssertEqual(BackupSharePairs.activeCipherTextBackupSharePair(in: client, for: .GoogleDrive)?.id, "ed-drive")
  }

  func test_activeCipherTextBackupSharePair_willReturnNil_whenNoPairIsCompletedForTheMethod() {
    // given
    let client = client([wallet(id: "w-secp", curve: .SECP256K1, pairs: [pair("icloud", .iCloud)])])

    // then
    XCTAssertNil(BackupSharePairs.activeCipherTextBackupSharePair(in: client, for: .GoogleDrive))
  }
}

// MARK: - completion tests

extension BackupSharePairsTests {
  func test_completion_willBeCompleted_whenEveryPairIsTheCompletedPairForTheMethod() {
    // given
    let client = client([
      wallet(id: "w-ed", curve: .ED25519, pairs: [pair("new-ed")]),
      wallet(id: "w-secp", curve: .SECP256K1, pairs: [pair("new-secp")])
    ])

    // then
    XCTAssertEqual(BackupSharePairs.completion(of: ["new-ed", "new-secp"], for: .GoogleDrive, in: client), .completed)
  }

  func test_completion_willBeIncomplete_whenPortalStillListsThePreviousBackup() {
    // given
    let client = client([
      wallet(id: "w-ed", curve: .ED25519, pairs: [pair("old-ed")]),
      wallet(id: "w-secp", curve: .SECP256K1, pairs: [pair("new-secp")])
    ])

    // then
    XCTAssertEqual(BackupSharePairs.completion(of: ["new-ed", "new-secp"], for: .GoogleDrive, in: client), .incomplete)
  }

  func test_completion_willBeIncomplete_whenThePairIsCompletedForAnotherMethod() {
    // given
    let client = client([wallet(id: "w-secp", curve: .SECP256K1, pairs: [pair("new-secp", .iCloud)])])

    // then
    XCTAssertEqual(BackupSharePairs.completion(of: ["new-secp"], for: .GoogleDrive, in: client), .incomplete)
  }

  func test_completion_willBeUnknown_whenThereAreNoPairs() {
    XCTAssertEqual(BackupSharePairs.completion(of: [], for: .GoogleDrive, in: client([])), .unknown)
  }
}

// MARK: - decryptedBackupSharePairIds tests

extension BackupSharePairsTests {
  func test_decryptedBackupSharePairIds_willReadThePairIdInsideIosJsonStringShares() {
    // given
    let plaintext = json([
      "ED25519": ["id": "ed-entry", "share": json(["backupSharePairId": "ed-pair", "share": "x"])],
      "SECP256K1": ["id": "secp-entry", "share": json(["backupSharePairId": "secp-pair", "share": "y"])]
    ])

    // then
    XCTAssertEqual(Set(BackupSharePairsTests.ids(plaintext)), ["ed-pair", "secp-pair"])
  }

  func test_decryptedBackupSharePairIds_willReadThePairIdInsideAndroidShareObjects() {
    // given
    let plaintext = json([
      "SECP256K1": ["curve": "SECP256K1", "share": ["backupSharePairId": "secp-pair", "share": "y"]]
    ])

    // then
    XCTAssertEqual(BackupSharePairsTests.ids(plaintext), ["secp-pair"])
  }

  func test_decryptedBackupSharePairIds_willReadThePairIdInsideBase64EncodedWebShares() {
    // given
    let share = Data(json(["backupSharePairId": "web-pair"]).utf8).base64EncodedString()
    let unpadded = share.trimmingCharacters(in: CharacterSet(charactersIn: "="))
    let plaintext = json(["secp256k1": ["id": "entry", "share": unpadded]])

    // then
    XCTAssertEqual(BackupSharePairsTests.ids(plaintext), ["web-pair"])
  }

  func test_decryptedBackupSharePairIds_willPreferTheSharePairIdOverTheEntryId() {
    // given
    let plaintext = json(["SECP256K1": ["id": "entry", "share": ["backupSharePairId": "inner"]]])

    // then
    XCTAssertEqual(BackupSharePairsTests.ids(plaintext), ["inner"])
  }

  func test_decryptedBackupSharePairIds_willFallBackToTheEntryId_whenTheShareCannotBeParsed() {
    // given
    let plaintext = json(["SECP256K1": ["id": "entry", "share": "not json or base64 json"]])

    // then
    XCTAssertEqual(BackupSharePairsTests.ids(plaintext), ["entry"])
  }

  func test_decryptedBackupSharePairIds_willTakeNothing_whenAParsedShareNamesNoPair() {
    // given
    let plaintext = json(["SECP256K1": ["id": "entry", "share": ["share": "y"]]])

    // then
    XCTAssertEqual(BackupSharePairsTests.ids(plaintext), [])
  }

  func test_decryptedBackupSharePairIds_willIgnoreNilPlaceholders() {
    // given
    let plaintext = json(["SECP256K1": ["id": "<nil>", "share": "unparseable"]])

    // then
    XCTAssertEqual(BackupSharePairsTests.ids(plaintext), [])
  }

  func test_decryptedBackupSharePairIds_willReadLegacySingleShareBackups() {
    // given
    let plaintext = json(["backupSharePairId": "legacy", "share": "y"])

    // then
    XCTAssertEqual(BackupSharePairsTests.ids(plaintext), ["legacy"])
  }

  func test_decryptedBackupSharePairIds_willIgnoreTheTopLevelPairId_whenCurveSharesExist() {
    // given
    let plaintext = json(["backupSharePairId": "top", "SECP256K1": ["share": ["backupSharePairId": "secp"]]])

    // then
    XCTAssertEqual(BackupSharePairsTests.ids(plaintext), ["secp"])
  }

  func test_decryptedBackupSharePairIds_willReturnNothing_whenThePlaintextIsNotAJsonObject() {
    XCTAssertEqual(BackupSharePairsTests.ids("not json"), [])
    XCTAssertEqual(BackupSharePairsTests.ids("[1, 2]"), [])
  }

  private static func ids(_ plaintext: String) -> [String] {
    BackupSharePairs.decryptedBackupSharePairIds(plaintext)
  }
}

// MARK: - assertActiveBackupSharePair tests

extension BackupSharePairsTests {
  private var activeClient: ClientResponse {
    client([
      wallet(id: "w-ed", curve: .ED25519, pairs: [pair("ed-active")]),
      wallet(id: "w-secp", curve: .SECP256K1, pairs: [pair("secp-active"), pair("secp-icloud", .iCloud)])
    ])
  }

  func test_assertActiveBackupSharePair_willPass_whenEveryPairIsCompleted() {
    // given
    let plaintext = json([
      "ED25519": ["share": ["backupSharePairId": "ed-active"]],
      "SECP256K1": ["share": ["backupSharePairId": "secp-active"]]
    ])

    // then
    XCTAssertNoThrow(try BackupSharePairs.assertActiveBackupSharePair(plaintext, in: activeClient))
  }

  func test_assertActiveBackupSharePair_willPass_whenThePairIsCompletedForAnotherMethod() {
    // given
    let plaintext = json(["SECP256K1": ["share": ["backupSharePairId": "secp-icloud"]]])

    // then
    XCTAssertNoThrow(try BackupSharePairs.assertActiveBackupSharePair(plaintext, in: activeClient))
  }

  func test_assertActiveBackupSharePair_willThrow_whenThePairBelongsToABackupThatNeverCompleted() {
    // given
    let plaintext = json(["SECP256K1": ["share": ["backupSharePairId": "secp-pending"]]])

    // then
    XCTAssertThrowsError(try BackupSharePairs.assertActiveBackupSharePair(plaintext, in: activeClient)) { error in
      XCTAssertEqual(error as? MpcError, .backupSharePairNotActive("secp-pending"))
    }
  }

  func test_assertActiveBackupSharePair_willRequireThePairOfEveryCurve() {
    // given
    let plaintext = json([
      "ED25519": ["share": ["backupSharePairId": "ed-pending"]],
      "SECP256K1": ["share": ["backupSharePairId": "secp-active"]]
    ])

    // then
    XCTAssertThrowsError(try BackupSharePairs.assertActiveBackupSharePair(plaintext, in: activeClient)) { error in
      XCTAssertEqual(error as? MpcError, .backupSharePairNotActive("ed-pending"))
    }
  }

  func test_assertActiveBackupSharePair_willSkipLegacyWalletLevelPairs() {
    // given
    let plaintext = json(["backupSharePairId": "w-secp"])

    // then
    XCTAssertNoThrow(try BackupSharePairs.assertActiveBackupSharePair(plaintext, in: activeClient))
  }

  func test_assertActiveBackupSharePair_willSkipSharesThatNameNoPair() {
    // given
    let plaintext = json(["SECP256K1": ["share": ["share": "y"]]])

    // then
    XCTAssertNoThrow(try BackupSharePairs.assertActiveBackupSharePair(plaintext, in: activeClient))
  }

  func test_assertActiveBackupSharePair_willThrow_whenTheClientHasNoCompletedPair() {
    // given
    let plaintext = json(["SECP256K1": ["share": ["backupSharePairId": "secp-active"]]])
    let client = client([wallet(id: "w-secp", curve: .SECP256K1, pairs: [pair("secp-active", .GoogleDrive, .incomplete)])])

    // then
    XCTAssertThrowsError(try BackupSharePairs.assertActiveBackupSharePair(plaintext, in: client))
  }
}

// MARK: - isDecryptFailure and isBackupKeyCandidate tests

extension BackupSharePairsTests {
  func test_isDecryptFailure_willMatchTheWrongKeyErrorOnly() {
    XCTAssertTrue(BackupSharePairs.isDecryptFailure(PortalMpcError(PortalError(code: 0, id: "DECRYPT_FAILED", message: "Failed to decrypt"))))
    XCTAssertFalse(BackupSharePairs.isDecryptFailure(PortalMpcError(PortalError(code: 0, id: "BAD_REQUEST", message: "Bad key"))))
    XCTAssertFalse(BackupSharePairs.isDecryptFailure(MpcError.unableToDecodeShare))
  }

  func test_isBackupKeyCandidate_willAcceptEvenLengthHexOnly() {
    XCTAssertTrue(BackupSharePairs.isBackupKeyCandidate(String(repeating: "a1", count: 32)))
    XCTAssertTrue(BackupSharePairs.isBackupKeyCandidate("ABCDEF0123456789"))
    XCTAssertFalse(BackupSharePairs.isBackupKeyCandidate(""))
    XCTAssertFalse(BackupSharePairs.isBackupKeyCandidate("abc"))
    XCTAssertFalse(BackupSharePairs.isBackupKeyCandidate("zz"))
    XCTAssertFalse(BackupSharePairs.isBackupKeyCandidate("test_value"))
    XCTAssertFalse(BackupSharePairs.isBackupKeyCandidate("ａｂ"))
  }

  func test_httpStatusCode_willReadTheStatusOfClientAndServerErrors() {
    XCTAssertEqual(PortalRequestsError.clientError("404 - {\"message\":\"gone\"}", url: "u").httpStatusCode, 404)
    XCTAssertEqual(PortalRequestsError.internalServerError("503 - ", url: "u").httpStatusCode, 503)
    XCTAssertEqual(PortalRequestsError.unauthorized.httpStatusCode, 401)
    XCTAssertNil(PortalRequestsError.couldNotParseHttpResponse.httpStatusCode)
  }
}
