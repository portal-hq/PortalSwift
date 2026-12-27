//
//  SignInStorage.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import Security

/// Where the last sign-in is kept between launches.
protocol SignInStorage {
  func load() -> SavedSignIn?
  func save(_ signIn: SavedSignIn) throws
  func clear()
}

/// Keeps it in the Keychain, because it holds the client's API key.
struct KeychainSignInStorage: SignInStorage {
  /// Keychain items outlive the app. This mark doesn't, so a new install starts signed out.
  private static let installMark = "hasSavedSignIn"

  let defaults: UserDefaults
  /// Tests use another name, so they never touch the app's own item.
  var service = "io.portalhq.example.sign-in"

  private var query: [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: "last"
    ]
  }

  func load() -> SavedSignIn? {
    guard defaults.bool(forKey: Self.installMark) else { return nil }
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else { return nil }
    return try? JSONDecoder().decode(SavedSignIn.self, from: data)
  }

  func save(_ signIn: SavedSignIn) throws {
    clear()
    let values: [CFString: Any] = try [
      kSecValueData: JSONEncoder().encode(signIn),
      kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    ]
    let status = SecItemAdd(query.merging(values) { $1 } as CFDictionary, nil)
    guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    defaults.set(true, forKey: Self.installMark)
  }

  func clear() {
    SecItemDelete(query as CFDictionary)
    defaults.removeObject(forKey: Self.installMark)
  }
}
