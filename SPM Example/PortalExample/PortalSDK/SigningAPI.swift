//
//  SigningAPI.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Signing with the user's wallet.
struct SigningAPI: SigningCalls {
  let connection: PortalConnection

  /// Signs a message the user can read, with `personal_sign`.
  func personalSign(_ message: String, chainID: String) async throws -> String {
    let portal = try await connection.portal()

    // docs:start personal-sign
    guard let address = await portal.getAddress(chainID) else {
      throw SigningError.noAddress(chainID: chainID)
    }
    // The message is sent as hex, so any text and any language works.
    let hexMessage = Data(message.utf8).hexText
    let response = try await portal.request(chainId: chainID, method: .personal_sign, params: [hexMessage, address])
    guard let signature = response.result as? String else {
      throw SigningError.notASignature
    }
    // docs:end personal-sign

    return signature
  }
}

enum SigningError: LocalizedError {
  case noAddress(chainID: String)
  case notASignature
  case noSigner
  case noAnswer(method: String)

  var errorDescription: String? {
    switch self {
    case let .noAddress(chainID): return "The wallet has no address on \(chainID)"
    case .notASignature: return "The SDK returned something that isn't a signature"
    case .noSigner: return "No address can have made this signature"
    case let .noAnswer(method): return "The network gave no answer to \(method), so the signature isn't checked"
    }
  }
}

/// The signing calls the use cases need.
protocol SigningCalls {
  func personalSign(_ message: String, chainID: String) async throws -> String
  /// The address that made a signature, as the network sees it.
  func signer(of signature: String, message: String) async throws -> String
  /// The address the wallet's signatures come from.
  func signingAddress(chainID: String) async throws -> String
}
