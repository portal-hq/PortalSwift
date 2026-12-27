//
//  SignerLookup.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// Finds out who made a signature. The network works it out and not the SDK, so it proves that a
/// signature is really the wallet's, which its format can't show.
extension SigningAPI {
  /// The same signature has the same signer on every EVM network, so one network is enough. Not
  /// every network can answer: Monad has no `web3_sha3`.
  private static let network = "eip155:11155111"
  /// Ethereum's built-in contract that says which address made a signature.
  private static let ecrecover = "0x0000000000000000000000000000000000000001"

  func signer(of signature: String, message: String) async throws -> String {
    let text = Data(message.utf8)
    let signedText = Data("\u{19}Ethereum Signed Message:\n\(text.count)".utf8) + text
    let hash = try await ask(.web3_sha3, [signedText.hexText])

    // `ecrecover` reads four values of 32 bytes: the hash, then v, r and s. A signature is r, s, v.
    let digits = signature.dropFirst(2)
    let v = String(repeating: "0", count: 62) + digits.suffix(2)
    let call = ["to": Self.ecrecover, "data": hash + v + digits.prefix(128)]
    let answer = try await ask(.eth_call, [call, "latest"])

    // The answer is empty when nobody can have made the signature.
    guard answer.count == 66 else { throw SigningError.noSigner }
    return "0x" + answer.suffix(40)
  }

  /// The address the wallet's signatures come from. A smart account signs with its owner's key,
  /// and that key has an address of its own.
  func signingAddress(chainID: String) async throws -> String {
    let portal = try await connection.portal()
    if try await portal.client?.isAccountAbstracted == true {
      return try await portal.evmAccountType.getAddresses(chainId: Self.network).eoaAddress
    }
    guard let address = await portal.getAddress(chainID) else {
      throw SigningError.noAddress(chainID: chainID)
    }
    return address
  }

  private func ask(_ method: PortalRequestMethod, _ params: [Any]) async throws -> String {
    let response = try await connection.portal().request(chainId: Self.network, method: method, params: params)
    guard let answer = (response.result as? PortalProviderRpcResponse)?.result else {
      throw SigningError.noAnswer(method: method.rawValue)
    }
    return answer
  }
}

extension Data {
  /// The bytes as `0x…`.
  var hexText: String { "0x" + map { String(format: "%02x", $0) }.joined() }
}
