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

  var title: String { rawValue.capitalized }
}

/// Who keeps the encrypted backups.
enum BackupMode: String, Codable, CaseIterable {
  case selfManaged = "self"
  case portalManaged = "portal"

  var title: String {
    switch self {
    case .selfManaged: return "Self-managed"
    case .portalManaged: return "Portal-managed"
    }
  }
}

/// Where a Google Drive backup is kept.
enum GoogleDriveFolder: String, Codable, CaseIterable {
  /// Hidden from the user, and only this app can read it.
  case appData
  /// Also looks in the visible folder, where older backups are.
  case appDataWithFallback
  case visible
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
  var googleDriveFolder = GoogleDriveFolder.appData
  var logLevel = LogLevel.info
  var confirmRealFunds = true
  var askBeforeSigning = false
}

extension AppOptions {
  /// Options saved by an older build don't have the newer ones. Those start with their default, and
  /// the saved ones are kept.
  init(from decoder: Decoder) throws {
    let saved = try decoder.container(keyedBy: CodingKeys.self)
    func read<Value: Decodable>(_ key: CodingKeys, _ option: WritableKeyPath<AppOptions, Value>) {
      if let value = try? saved.decode(Value.self, forKey: key) { self[keyPath: option] = value }
    }
    read(.environment, \.environment)
    read(.backupMode, \.backupMode)
    read(.isAccountAbstracted, \.isAccountAbstracted)
    read(.useEnclave, \.useEnclave)
    read(.usePresignatures, \.usePresignatures)
    read(.usePreGeneratedWallet, \.usePreGeneratedWallet)
    read(.googleDriveFolder, \.googleDriveFolder)
    read(.logLevel, \.logLevel)
    read(.confirmRealFunds, \.confirmRealFunds)
    read(.askBeforeSigning, \.askBeforeSigning)
  }

  /// The options of a first launch. `ENV` in `Secrets.xcconfig` picks the environment.
  init(buildValues: [String: Any]) {
    let name = (buildValues["ENV"] as? String)?.trimmingCharacters(in: .whitespaces).lowercased()
    environment = name.flatMap(PortalEnvironment.init) ?? .production
  }
}
