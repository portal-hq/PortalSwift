//
//  Auth0StorageTypes.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import Foundation

/// Errors specific to Auth0Storage operations.
public enum Auth0StorageError: LocalizedError, Equatable {
  /// The client API key has not been set on the Auth0Storage instance.
  case noApiKey
  /// The getToken callback returned nil, meaning no Auth0 user is signed in.
  case tokenUnavailable
  /// The TBS endpoint returned an unexpected response.
  case unexpectedResponse(String)
  /// A non-401 request to TBS failed with the given underlying error.
  case requestFailed(underlying: Error)
  /// Delete is not supported for Auth0 backup storage.
  case deleteNotSupported

  public static func == (lhs: Auth0StorageError, rhs: Auth0StorageError) -> Bool {
    switch (lhs, rhs) {
    case (.noApiKey, .noApiKey),
      (.tokenUnavailable, .tokenUnavailable),
      (.deleteNotSupported, .deleteNotSupported):
      return true
    case (.unexpectedResponse(let l), .unexpectedResponse(let r)):
      return l == r
    case (.requestFailed(let l), .requestFailed(let r)):
      return l.localizedDescription == r.localizedDescription
    default:
      return false
    }
  }

  public var errorDescription: String? {
    switch self {
    case .noApiKey:
      return "Auth0Storage: No API key set. Ensure Auth0Storage is registered via portal.registerBackupMethod()."
    case .tokenUnavailable:
      return "Auth0Storage: Auth0 token unavailable. Ensure the user is signed in to Auth0 before performing backup operations."
    case .unexpectedResponse(let message):
      return "Auth0Storage: Unexpected response from TBS - \(message)"
    case .requestFailed(let underlying):
      return "Auth0Storage: Request to TBS failed - \(underlying.localizedDescription)"
    case .deleteNotSupported:
      return "Auth0Storage: Delete is not supported for Auth0 backup storage."
    }
  }
}

/// Response from GET /v1/backup/encrypt-key.
public struct Auth0EncryptionKeyResponse: Codable {
  public let encryptionKey: String
}

/// Request body for PUT /v1/backup/encrypt-key.
public struct Auth0StoreEncryptionKeyRequest: Codable {
  public let encryptionKey: String
}
