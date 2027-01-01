//
//  PortalCredentialSource.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//

import Foundation
import PortalSwift

/// Which credential a `Portal` should be built from.
///
/// `Equatable` by session **identity**, not by token: two sessions are the same session only
/// when they are the same object, and comparing them any other way would mean reading
/// `getToken()` — which this type deliberately never does.
enum PortalCredentialSource: Equatable {
  /// A Client Auth session; `Portal(credentials:)`.
  case session(PortalSession)
  /// A custodian-issued Client API Key; `Portal(_:)`.
  case apiKey(String)

  static func == (lhs: PortalCredentialSource, rhs: PortalCredentialSource) -> Bool {
    switch (lhs, rhs) {
    case let (.session(left), .session(right)):
      return left === right
    case let (.apiKey(left), .apiKey(right)):
      return left == right
    case (.session, .apiKey), (.apiKey, .session):
      return false
    }
  }
}
