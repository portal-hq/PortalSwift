//
//  BuildInfo.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import UIKit

/// Which SDK code this build was made from. `add-build-files.sh` writes it at build time.
struct BuildInfo: Codable, Equatable {
  let sdkVersion: String
  let sdkCommit: String
  let sdkBranch: String
  let sdkHasUncommittedChanges: Bool
  let sdkSource: String
  let buildType: String
  let appBuild: String

  /// `9.0.0 (3e587e64, changed)`, where "changed" means the source had uncommitted changes.
  var sdk: String { "\(sdkVersion) (\(sdkCommit)\(sdkHasUncommittedChanges ? ", changed" : ""))" }
  var app: String { "\(appBuild), \(buildType)" }

  static func read(from bundle: Bundle) throws -> BuildInfo {
    guard let url = bundle.url(forResource: "build-info", withExtension: "json") else { throw CocoaError(.fileNoSuchFile) }
    return try JSONDecoder().decode(BuildInfo.self, from: Data(contentsOf: url))
  }
}

struct DeviceInfo: Codable, Equatable {
  /// The simulator's own ID. A phone doesn't tell an app its serial number, so there it is the ID
  /// iOS gives this app on this phone.
  let id: String
  let name: String
  let model: String
  let osVersion: String

  @MainActor static var current: DeviceInfo {
    let environment = ProcessInfo.processInfo.environment
    return DeviceInfo(
      id: environment["SIMULATOR_UDID"] ?? UIDevice.current.identifierForVendor?.uuidString ?? "",
      name: environment["SIMULATOR_DEVICE_NAME"] ?? UIDevice.current.name,
      model: environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine,
      osVersion: UIDevice.current.systemVersion
    )
  }

  private static var machine: String {
    var info = utsname()
    uname(&info)
    return withUnsafeBytes(of: info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
  }
}
