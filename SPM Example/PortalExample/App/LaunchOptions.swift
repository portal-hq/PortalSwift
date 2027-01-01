//
//  LaunchOptions.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Options a test passes when it starts the app, like `-pe.environment staging`. They change the
/// options for this launch only. They can open a use case, and never run one.
struct LaunchOptions {
  static let names = [
    "pe.environment", "pe.backupMode", "pe.accountAbstraction", "pe.signOut", "pe.enclave", "pe.presignatures",
    "pe.preGeneratedWallet", "pe.logLevel", "pe.confirmRealFunds", "pe.askBeforeSigning", "pe.open", "pe.inputs"
  ]

  private let values: [String: String]

  init(values: [String: String]) {
    self.values = values
  }

  /// iOS puts launch arguments of the form `-name value` in the argument domain of `UserDefaults`.
  init(defaults: UserDefaults) {
    let arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
    values = Self.names.reduce(into: [:]) { result, name in
      result[name] = arguments[name].map { "\($0)" }
    }
  }

  var shouldSignOut: Bool { flag("pe.signOut") == true }

  /// A use-case ID or a screen name.
  var screenToOpen: String? { values["pe.open"] }

  /// Inputs of the use case it opens, like `to=0x1&token=USDC`. They replace the default ones.
  var inputs: [String: String] {
    var query = URLComponents()
    query.percentEncodedQuery = values["pe.inputs"]
    return (query.queryItems ?? []).reduce(into: [:]) { $0[$1.name] = $1.value }
  }

  func applied(to options: AppOptions) -> AppOptions {
    var result = options
    set(\.environment, of: &result, to: choice("pe.environment"))
    set(\.backupMode, of: &result, to: choice("pe.backupMode"))
    set(\.isAccountAbstracted, of: &result, to: flag("pe.accountAbstraction"))
    set(\.useEnclave, of: &result, to: flag("pe.enclave"))
    set(\.usePresignatures, of: &result, to: flag("pe.presignatures"))
    set(\.usePreGeneratedWallet, of: &result, to: flag("pe.preGeneratedWallet"))
    set(\.logLevel, of: &result, to: choice("pe.logLevel"))
    set(\.confirmRealFunds, of: &result, to: flag("pe.confirmRealFunds"))
    set(\.askBeforeSigning, of: &result, to: flag("pe.askBeforeSigning"))
    return result
  }

  private func set<Value>(_ option: WritableKeyPath<AppOptions, Value>, of options: inout AppOptions, to value: Value?) {
    if let value { options[keyPath: option] = value }
  }

  private func choice<Value: RawRepresentable>(_ name: String) -> Value? where Value.RawValue == String {
    values[name].flatMap(Value.init)
  }

  private func flag(_ name: String) -> Bool? {
    switch values[name] {
    case "on": return true
    case "off": return false
    default: return nil
    }
  }
}
