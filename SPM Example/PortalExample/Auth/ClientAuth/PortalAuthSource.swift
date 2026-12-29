//
//  PortalAuthSource.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// What `PortalAuth` is created with.
struct PortalAuthSetup: Equatable {
  let config: ClientAuthConfig
  let apiHost: String
  let isAccountAbstracted: Bool
}

/// Owns the one `PortalAuth` of the app. It remembers the sign-in that is going on, so a new one
/// is created only when the choices on the Sign in screen have changed.
@MainActor
final class PortalAuthSource {
  private let setup: () -> PortalAuthSetup
  private var current: (setup: PortalAuthSetup, auth: PortalAuth)?

  init(setup: @escaping () -> PortalAuthSetup) {
    self.setup = setup
  }

  var isSetUp: Bool { setup().config.isConfigured }
  var redirectURL: String { setup().config.redirectUrl }

  func auth() throws -> PortalAuth {
    let setup = setup()
    if let current, current.setup == setup { return current.auth }
    guard setup.config.isConfigured else { throw ClientAuthNotSetUp(missingKeys: setup.config.missingKeys) }
    let auth = try PortalAuth(
      authEnvironmentId: setup.config.authEnvironmentId,
      redirectUrl: setup.config.redirectUrl,
      apiHost: setup.apiHost,
      magicLink: setup.config.magicLink,
      isAccountAbstracted: setup.isAccountAbstracted
    )
    current = (setup, auth)
    return auth
  }
}

struct ClientAuthNotSetUp: LocalizedError {
  let missingKeys: [String]
  var errorDescription: String? { "Add these to Secrets.xcconfig first: \(missingKeys.joined(separator: ", "))" }
}
