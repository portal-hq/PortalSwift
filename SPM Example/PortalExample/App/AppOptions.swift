//
//  AppOptions.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Named apart from SwiftUI's `@Environment`.
enum PortalEnvironment: String, Codable, CaseIterable {
  case production, staging, local
}

/// Who keeps the encrypted backups.
enum BackupMode: String, Codable, CaseIterable {
  case selfManaged = "self"
  case portalManaged = "portal"
}

enum LogLevel: String, Codable, CaseIterable {
  case none, error, warn, info, debug
}

/// Everything a person can choose in the app. It is saved, and it is part of every run record.
struct AppOptions: Codable, Equatable {
  var environment = PortalEnvironment.production
  var backupMode = BackupMode.portalManaged
  var isAccountAbstracted = false
  var useEnclave = false
  var usePresignatures = false
  var usePreGeneratedWallet = true
  var logLevel = LogLevel.info
  var confirmRealFunds = true
  var askBeforeSigning = false
}

extension AppOptions {
  /// The options of a first launch. `ENV` in `Secrets.xcconfig` picks the environment.
  init(buildValues: [String: Any]) {
    let name = (buildValues["ENV"] as? String)?.trimmingCharacters(in: .whitespaces).lowercased()
    environment = name.flatMap(PortalEnvironment.init) ?? .production
  }
}
