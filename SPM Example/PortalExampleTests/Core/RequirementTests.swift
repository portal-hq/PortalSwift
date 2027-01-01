//
//  RequirementTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

final class RequirementTests: XCTestCase {
  func testALockedUseCaseSaysWhy() throws {
    let entry = try CatalogEntry.sample(requires: ["signedIn", "walletOnDevice"])
    XCTAssertEqual(entry.lockReason(in: AppState()), "Needs sign in")
    XCTAssertEqual(entry.lockReason(in: AppState(account: .demoUser)), "Needs a wallet")
    XCTAssertEqual(entry.lockReason(in: AppState(account: .demoUser, hasWallet: true)), "Needs recovery")
    XCTAssertNil(entry.lockReason(in: .ready))
  }

  func testAFailedLoadDoesNotReadAsNoWallet() throws {
    let state = AppState(account: .demoUser, walletProblem: "offline")
    XCTAssertEqual(try CatalogEntry.sample(requires: ["walletOnDevice"]).lockReason(in: state), "Couldn't load the wallet")
  }

  func testAUseCaseOfTheOtherPlatformIsLocked() throws {
    XCTAssertEqual(try CatalogEntry.sample(ios: "later").lockReason(in: .ready), "Not available yet")
    XCTAssertEqual(try CatalogEntry.sample(ios: "never").lockReason(in: .ready), "Not available on iOS")
  }

  func testANeedOnlyARunCanSettleDoesNotLock() throws {
    XCTAssertNil(try CatalogEntry.sample(requires: ["funds:eip155:10143", "role:read"]).lockReason(in: .ready))
  }

  func testABackupIsFoundByItsMethod() throws {
    let recover = try CatalogEntry.sample(requires: ["backup:passkeyPrf"])
    XCTAssertEqual(recover.lockReason(in: .backedUp), "Needs a backup with Passkey PRF")
    XCTAssertNil(recover.lockReason(in: AppState(hasWallet: true, backupMethods: ["Password", "Passkey PRF"])))
  }

  func testAnUnknownRequirementIsAnError() {
    XCTAssertThrowsError(try CatalogEntry.sample(requires: ["signedin"]))
    XCTAssertThrowsError(try CatalogEntry.sample(requires: ["os:new"]))
  }
}
