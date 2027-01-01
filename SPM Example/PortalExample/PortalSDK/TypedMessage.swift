//
//  TypedMessage.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// The smallest useful typed data (EIP-712): one text, tied to one network. A wallet shows the
/// user its fields by name.
struct TypedMessage {
  let contents: String
  /// The number of the network, like 10143.
  let chainNumber: UInt64

  private static let appName = "Portal example"

  /// What the SDK signs.
  func json() throws -> String {
    let typedData: [String: Any] = [
      "types": [
        "EIP712Domain": [["name": "name", "type": "string"], ["name": "chainId", "type": "uint256"]],
        "Mail": [["name": "contents", "type": "string"]]
      ],
      "primaryType": "Mail",
      "domain": ["name": Self.appName, "chainId": "\(chainNumber)"],
      "message": ["contents": contents]
    ]
    return try String(decoding: JSONSerialization.data(withJSONObject: typedData, options: .sortedKeys), as: UTF8.self)
  }

  /// The hash that gets signed, worked out from EIP-712 and not by the SDK.
  func hash(_ keccak: (Data) async throws -> Data) async throws -> Data {
    func hash(_ text: String) async throws -> Data { try await keccak(Data(text.utf8)) }
    let number = Data(count: 24) + withUnsafeBytes(of: chainNumber.bigEndian) { Data($0) }

    let domainFields = try await hash("EIP712Domain(string name,uint256 chainId)") + hash(Self.appName) + number
    let mailFields = try await hash("Mail(string contents)") + hash(contents)
    let parts = try await keccak(domainFields) + keccak(mailFields)
    return try await keccak(Data([0x19, 0x01]) + parts)
  }
}

extension TypedMessage {
  /// `chainID` is like `eip155:10143`.
  init(contents: String, chainID: String) {
    self.init(contents: contents, chainNumber: chainID.split(separator: ":").last.flatMap { UInt64($0) } ?? 0)
  }
}
