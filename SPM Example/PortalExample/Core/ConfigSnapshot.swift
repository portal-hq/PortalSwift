//
//  ConfigSnapshot.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// The settings a run used, so two results can be compared.
struct ConfigSnapshot: Codable, Equatable {
  let options: AppOptions
  let signIn: String
  let isAccountAbstracted: Bool
  /// Who was signed in.
  let user: MaskedText?
  let build: BuildInfo
  let device: DeviceInfo

  /// The snapshot for a person to read, on screen and in shared files.
  func rows(showingSensitive: Bool) -> [(label: String, value: String)] {
    [
      ("Environment", options.environment.title),
      ("Backups", options.backupMode.title),
      ("Account", user == nil ? "Not signed in" : isAccountAbstracted ? "Smart" : "Normal"),
      ("SDK options", options.enabledSDKOptions),
      ("SDK", build.sdk),
      ("App build", build.app),
      ("Device", "\(device.name), iOS \(device.osVersion)")
    ] + (user.map { [("User", $0.text(showingSensitive: showingSensitive))] } ?? [])
  }
}

extension AppOptions {
  /// The options `Portal` is created with that are on.
  var enabledSDKOptions: String {
    let all = [(useEnclave, "Enclave"), (usePresignatures, "Presignatures"), (usePreGeneratedWallet, "Pre-generated wallet")]
    let enabled = all.filter(\.0).map(\.1)
    return enabled.isEmpty ? "None" : enabled.joined(separator: ", ")
  }
}
