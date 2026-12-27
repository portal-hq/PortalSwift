//
//  Models.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// A user of the demo backend, which stands in for a client's own server.
struct UserResult: Codable, Equatable {
  let clientApiKey: String
  let clientId: String
  /// The user's ID on the demo backend, as it appears in a path.
  let exchangeUserId: String
  let username: String
}

extension UserResult {
  /// The backend sends `exchangeUserId` as text on some routes and as a number on others.
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    clientApiKey = try container.decode(String.self, forKey: .clientApiKey)
    clientId = try container.decode(String.self, forKey: .clientId)
    username = try container.decode(String.self, forKey: .username)

    let id = try container.decode(ExchangeUserIdValue.self, forKey: .exchangeUserId)
    guard let normalized = normalizeExchangeUserId(id) else {
      throw DecodingError.dataCorruptedError(forKey: .exchangeUserId, in: container, debugDescription: "Not a usable ID")
    }
    exchangeUserId = normalized
  }
}

struct CipherTextResult: Codable {
  let cipherText: String
}

struct OrgShareResult: Codable {
  let orgShare: String
}

enum PortalExampleAppError: LocalizedError {
  case backupConfigMismatch(String)
  case clientInformationUnavailable(String = "Client information unavailable")

  var errorDescription: String? {
    switch self {
    case let .backupConfigMismatch(message), let .clientInformationUnavailable(message): return message
    }
  }
}
