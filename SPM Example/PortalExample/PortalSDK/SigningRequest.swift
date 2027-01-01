//
//  SigningRequest.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// A signature that waits for the user's answer.
struct SigningRequest: Identifiable {
  let id: String
  let method: String
  let chainID: String
  /// What gets signed, as text a person can read.
  let content: String
}

extension SigningRequest {
  init(_ request: PortalProviderRequestWithId) {
    let params = request.params?.map(\.value) ?? []
    // The second value of `personal_sign` is the signer's own address.
    let signed = request.method == .personal_sign ? Array(params.prefix(1)) : params
    self.init(
      id: request.id, method: request.method.rawValue, chainID: request.chainId,
      content: signed.map(Self.readable).filter { !$0.isEmpty }.joined(separator: "\n")
    )
  }

  /// A message arrives as hex. Hex that isn't text, like a hash or an address, stays as it is.
  private static func readable(_ value: Any) -> String {
    let tree = ResultTree(value)
    guard case let .text(text) = tree else { return tree.json }
    guard text.hasPrefix("0x"), let data = try? Data(hexText: text) else { return text }
    return String(data: data, encoding: .utf8) ?? text
  }
}
