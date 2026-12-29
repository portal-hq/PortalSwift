//
//  AppConfig.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Where Portal's services are for one environment.
struct PortalHosts: Equatable {
  let api: String
  let mpc: String
  let enclave: String
  let webAuthn: String
  let relyingParty: String

  static func of(_ environment: PortalEnvironment) -> PortalHosts {
    switch environment {
    case .production:
      return PortalHosts(
        api: "api.portalhq.io", mpc: "mpc.portalhq.io", enclave: "mpc-client.portalhq.io",
        webAuthn: "backup.web.portalhq.io", relyingParty: "portalhq.io"
      )
    case .staging:
      return PortalHosts(
        api: "api.portalhq.dev", mpc: "mpc.portalhq.dev", enclave: "mpc-client.portalhq.dev",
        webAuthn: "backup.portalhq.dev", relyingParty: "portalhq.dev"
      )
    case .local:
      return PortalHosts(
        api: "localhost:3001", mpc: "localhost:3002", enclave: "localhost:8081",
        webAuthn: "localhost:8080", relyingParty: "localhost"
      )
    }
  }
}

/// The addresses and keys that go with an environment and a backup mode. The keys come from
/// `Secrets.xcconfig` through `Info.plist`.
struct AppConfig {
  let hosts: PortalHosts
  let demoBackendURL: String
  /// `nil` when the build has none, so sign-in can say so.
  let demoBackendKey: String?
  let googleClientID: String
  /// `nil` when the build has none. Portal then uses the key from its dashboard.
  let zeroXKey: String?
  let clientAuth: ClientAuthConfig

  init(environment: PortalEnvironment, backupMode: BackupMode, buildValues: [String: Any]) {
    /// A name missing from `Secrets.xcconfig` arrives as empty text.
    func value(_ name: String) -> String {
      (buildValues[name] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    let isPortalManaged = backupMode == .portalManaged
    let mode = isPortalManaged ? "BACKUP_WITH_PORTAL_" : ""
    // A local backend has no keys of its own for Portal sign-in, so it uses the staging ones.
    let keys = environment == .production ? "PROD" : "STAGING"

    hosts = .of(environment)
    googleClientID = value("GDRIVE_CLIENT_ID")
    zeroXKey = value("SWAPS_API_KEY").isEmpty ? nil : value("SWAPS_API_KEY")

    switch environment {
    case .production:
      demoBackendURL = isPortalManaged ? "https://prod-portalex-backup-with-portal.onrender.com" : "https://portalex-mpc.portalhq.io"
    case .staging:
      demoBackendURL = "https://staging-portalex-" + (isPortalManaged ? "backup-with-portal" : "mpc-service") + ".onrender.com"
    case .local:
      demoBackendURL = "http://localhost:3010"
    }

    let demoKey = value("PORTAL_EX_\(mode)\(keys)_API_KEY")
    // The local demo backend doesn't check the key.
    demoBackendKey = environment == .local ? "" : demoKey.isEmpty ? nil : demoKey

    let prefix = "AUTH_\(mode)\(keys)"
    clientAuth = ClientAuthConfig(
      authEnvironmentId: value("\(prefix)_ENVIRONMENT_ID"),
      redirectUrl: value("\(prefix)_REDIRECT_URL"),
      magicLinkFromEmail: value("\(prefix)_MAGIC_LINK_FROM_EMAIL"),
      magicLinkTemplateId: value("\(prefix)_MAGIC_LINK_TEMPLATE_ID"),
      keyPrefix: prefix
    )
  }
}
