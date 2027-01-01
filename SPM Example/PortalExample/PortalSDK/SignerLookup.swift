//
//  SignerLookup.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// What a signature was made over.
enum SignedContent {
  /// A text, signed as an Ethereum message.
  case message(String)
  case typed(TypedMessage)
  /// A hash, signed as it is.
  case hash(String)
}

/// Finds out who made a signature. The network works it out and not the SDK, so it proves that a
/// signature is really the wallet's, which its format can't show.
extension SigningAPI {
  /// The same signature has the same signer on every EVM network, so one network is enough. Not
  /// every network can answer: Monad has no `web3_sha3`.
  private static let network = "eip155:11155111"
  /// Ethereum's built-in contract that says which address made a signature.
  private static let ecrecover = "0x0000000000000000000000000000000000000001"

  func signer(of signature: String, over content: SignedContent) async throws -> String {
    let hash = try await hash(of: content)

    // `ecrecover` reads four values of 32 bytes: the hash, then v, r and s. A signature is r, s, v,
    // and v counts from 27, or from 0 in a raw signature.
    let bytes = try Data(hexText: signature)
    guard bytes.count == 65, let last = bytes.last else { throw SigningError.notASignature }
    let v = Data(count: 31) + [last < 27 ? last + 27 : last]
    let call = ["to": Self.ecrecover, "data": (hash + v + bytes.prefix(64)).hexText]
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

  /// The Ethereum address of a public key: the last 20 bytes of its hash.
  func address(ofPublicKey publicKey: String) async throws -> String {
    try await "0x" + keccak(Data(hexText: publicKey)).hexText.suffix(40)
  }

  /// The hash a wallet signs for this content.
  private func hash(of content: SignedContent) async throws -> Data {
    switch content {
    case let .hash(hash): return try Data(hexText: hash)
    case let .typed(message): return try await message.hash(keccak)
    case let .message(text): return try await keccak(Data("\u{19}Ethereum Signed Message:\n\(text.utf8.count)\(text)".utf8))
    }
  }

  private func keccak(_ data: Data) async throws -> Data {
    try await Data(hexText: ask(.web3_sha3, [data.hexText]))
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

  /// Reads hex, with or without `0x`.
  init(hexText: String) throws {
    let digits = Array(hexText.hasPrefix("0x") ? hexText.dropFirst(2) : hexText[...])
    let bytes = stride(from: 0, to: digits.count, by: 2).compactMap { UInt8(String(digits[$0 ..< Swift.min($0 + 2, digits.count)]), radix: 16) }
    guard digits.count.isMultiple(of: 2), bytes.count == digits.count / 2 else { throw NotHex() }
    self = Data(bytes)
  }
}

struct NotHex: LocalizedError {
  var errorDescription: String? { "This isn't hex. It needs an even number of the digits 0 to 9 and a to f" }
}
