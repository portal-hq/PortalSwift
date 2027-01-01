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
    let (portal, address) = try await wallet(on: chainID)

    // docs:start personal-sign
    // The message is sent as hex, so any text and any language works.
    let hexMessage = Data(message.utf8).hexText
    let response = try await portal.request(chainId: chainID, method: .personal_sign, params: [hexMessage, address])
    // docs:end personal-sign

    return try response.text()
  }

  /// Signs a message with the older `eth_sign`. Portal signs the first parameter, so the message
  /// comes before the address, as in `personal_sign`.
  func ethSign(_ message: String, chainID: String) async throws -> String {
    let (portal, address) = try await wallet(on: chainID)

    // docs:start eth-sign
    let hexMessage = Data(message.utf8).hexText
    let response = try await portal.request(chainId: chainID, method: .eth_sign, params: [hexMessage, address])
    // docs:end eth-sign

    return try response.text()
  }

  /// Signs typed data with `eth_signTypedData_v4`, so the user sees named fields and not one hash.
  func signTypedData(_ message: TypedMessage, chainID: String) async throws -> String {
    let (portal, address) = try await wallet(on: chainID)
    let typedData = try message.json()

    // docs:start sign-typed-data
    let response = try await portal.request(chainId: chainID, method: .eth_signTypedData_v4, params: [address, typedData])
    // docs:end sign-typed-data

    return try response.text()
  }

  /// Signs a hash exactly as it is. Use it for a chain or a format the SDK doesn't know.
  func rawSign(_ hash: String, chainID: String) async throws -> String {
    let portal = try await connection.portal()

    // docs:start raw-sign
    // The hash goes in without `0x`, and the signature comes back without it.
    let digits = hash.hasPrefix("0x") ? String(hash.dropFirst(2)) : hash
    let response = try await portal.rawSign(message: digits, chainId: chainID)
    // docs:end raw-sign

    return try response.text()
  }

  /// Signs a transaction without sending it. Portal fills in the nonce and the gas.
  func signTransaction(to recipient: String, value: String, chainID: String) async throws -> String {
    let (portal, address) = try await wallet(on: chainID)

    // docs:start sign-transaction
    let transaction = ["from": address, "to": recipient, "value": value]
    let response = try await portal.request(chainId: chainID, method: .eth_signTransaction, params: [transaction])
    // docs:end sign-transaction

    return try response.text()
  }

  /// Signs a user operation without sending it. Only a smart account has these.
  func signUserOperation(callData: String, chainID: String) async throws -> SignedUserOperation {
    let (portal, address) = try await wallet(on: chainID)

    // docs:start sign-user-operation
    let operation = [
      "sender": address,
      "nonce": "0x0",
      "callData": callData,
      "callGasLimit": "0x5208",
      "verificationGasLimit": "0x5208",
      "preVerificationGas": "0x5208",
      "maxFeePerGas": "0x1",
      "maxPriorityFeePerGas": "0x1"
    ]
    let response = try await portal.request(chainId: chainID, method: .eth_signUserOperation, params: [operation])
    // The answer is the signed operation as JSON, written in hex.
    let json = try Data(hexText: response.text())
    return try JSONDecoder().decode(SignedUserOperation.self, from: json)
    // docs:end sign-user-operation
  }

  private func wallet(on chainID: String) async throws -> (portal: Portal, address: String) {
    let portal = try await connection.portal()
    guard let address = await portal.getAddress(chainID) else {
      throw SigningError.noAddress(chainID: chainID)
    }
    return (portal, address)
  }
}

struct SignedUserOperation: Decodable {
  let sender: String
  let nonce: String
  let callData: String
  let signature: String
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

private extension PortalProviderResult {
  func text() throws -> String {
    guard let text = result as? String else { throw SigningError.notASignature }
    return text
  }
}

/// The signing calls the use cases need.
protocol SigningCalls {
  func personalSign(_ message: String, chainID: String) async throws -> String
  func ethSign(_ message: String, chainID: String) async throws -> String
  func signTypedData(_ message: TypedMessage, chainID: String) async throws -> String
  func rawSign(_ hash: String, chainID: String) async throws -> String
  func signTransaction(to recipient: String, value: String, chainID: String) async throws -> String
  func signUserOperation(callData: String, chainID: String) async throws -> SignedUserOperation
  /// The address that made a signature, as the network sees it.
  func signer(of signature: String, over content: SignedContent) async throws -> String
  /// The address the wallet's signatures come from.
  func signingAddress(chainID: String) async throws -> String
  func address(ofPublicKey publicKey: String) async throws -> String
}
