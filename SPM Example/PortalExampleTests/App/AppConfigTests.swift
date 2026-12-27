//
//  AppConfigTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

final class AppConfigTests: XCTestCase {
  private let values = [
    "PORTAL_EX_PROD_API_KEY": " prod-self ",
    "PORTAL_EX_STAGING_API_KEY": "staging-self",
    "PORTAL_EX_BACKUP_WITH_PORTAL_PROD_API_KEY": "prod-portal",
    "PORTAL_EX_BACKUP_WITH_PORTAL_STAGING_API_KEY": "",
    "AUTH_PROD_ENVIRONMENT_ID": "auth-prod-self",
    "AUTH_STAGING_ENVIRONMENT_ID": "auth-staging-self",
    "AUTH_BACKUP_WITH_PORTAL_PROD_ENVIRONMENT_ID": "auth-prod-portal",
    "AUTH_BACKUP_WITH_PORTAL_STAGING_ENVIRONMENT_ID": "auth-staging-portal"
  ]

  private func config(_ environment: PortalEnvironment, _ mode: BackupMode) -> AppConfig {
    AppConfig(environment: environment, backupMode: mode, buildValues: values)
  }

  func testEachPairHasItsOwnBackendAndKeys() {
    let productionSelf = config(.production, .selfManaged)
    XCTAssertEqual(productionSelf.demoBackendURL, "https://portalex-mpc.portalhq.io")
    XCTAssertEqual(productionSelf.demoBackendKey, "prod-self")
    XCTAssertEqual(productionSelf.clientAuth.authEnvironmentId, "auth-prod-self")
    XCTAssertEqual(productionSelf.hosts.api, "api.portalhq.io")

    let productionPortal = config(.production, .portalManaged)
    XCTAssertEqual(productionPortal.demoBackendURL, "https://prod-portalex-backup-with-portal.onrender.com")
    XCTAssertEqual(productionPortal.demoBackendKey, "prod-portal")
    XCTAssertEqual(productionPortal.clientAuth.authEnvironmentId, "auth-prod-portal")

    let stagingSelf = config(.staging, .selfManaged)
    XCTAssertEqual(stagingSelf.demoBackendURL, "https://staging-portalex-mpc-service.onrender.com")
    XCTAssertEqual(stagingSelf.demoBackendKey, "staging-self")
    XCTAssertEqual(stagingSelf.clientAuth.authEnvironmentId, "auth-staging-self")
    XCTAssertEqual(stagingSelf.hosts.api, "api.portalhq.dev")

    let stagingPortal = config(.staging, .portalManaged)
    XCTAssertEqual(stagingPortal.demoBackendURL, "https://staging-portalex-backup-with-portal.onrender.com")
    XCTAssertNil(stagingPortal.demoBackendKey, "An empty value means there is no key")
    XCTAssertEqual(stagingPortal.clientAuth.authEnvironmentId, "auth-staging-portal")
  }

  func testTheFirstLaunchFollowsTheBuildValue() {
    XCTAssertEqual(AppOptions(buildValues: ["ENV": " Staging "]).environment, .staging)
    XCTAssertEqual(AppOptions(buildValues: ["ENV": "local"]).environment, .local)
    XCTAssertEqual(AppOptions(buildValues: ["ENV": ""]).environment, .production)
    XCTAssertEqual(AppOptions(buildValues: [:]), AppOptions())
  }

  func testLocalNeedsNoKeyAndUsesTheStagingSignIn() {
    let local = config(.local, .selfManaged)
    XCTAssertEqual(local.demoBackendURL, "http://localhost:3010")
    XCTAssertEqual(local.demoBackendKey, "")
    XCTAssertEqual(local.clientAuth.authEnvironmentId, "auth-staging-self")
  }
}
