//
//  BlockaidScanAddressResponse.swift
//  PortalSwift
//
//  Created by Ahmed Ragab
//

import Foundation

// MARK: - BlockaidScanAddressResponse

public struct BlockaidScanAddressResponse: Codable {
  public let data: BlockaidScanAddressData?
}

public struct BlockaidScanAddressData: Codable {
  public let rawResponse: BlockaidScanAddressRawResponse
}

public struct BlockaidScanAddressRawResponse: Codable {
  public let resultType: String
  /// The address's features, when Blockaid returns them as objects.
  public let features: [BlockaidAddressFeature]?
  public let error: String?
  /// The address's feature IDs, when Blockaid returns `features` as a list of strings.
  /// Both `features` and `featureIds` are `nil` when `features` has any other shape.
  public let featureIds: [String]?

  private enum CodingKeys: String, CodingKey {
    case features, error
    case resultType = "result_type"
  }
}

// Declared in an extension so the memberwise initializer is kept.
public extension BlockaidScanAddressRawResponse {
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.resultType = try container.decode(String.self, forKey: .resultType)
    self.error = try container.decodeIfPresent(String.self, forKey: .error)
    if let objects = try? container.decodeIfPresent([BlockaidAddressFeature].self, forKey: .features) {
      self.features = objects
      self.featureIds = nil
    } else if let ids = try? container.decodeIfPresent([String].self, forKey: .features) {
      self.features = nil
      self.featureIds = ids
    } else {
      self.features = nil
      self.featureIds = nil
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(self.resultType, forKey: .resultType)
    if let features = self.features {
      try container.encode(features, forKey: .features)
    } else if let featureIds = self.featureIds {
      try container.encode(featureIds, forKey: .features)
    }
    try container.encodeIfPresent(self.error, forKey: .error)
  }
}

// MARK: - BlockaidAddressFeature

public struct BlockaidAddressFeature: Codable {
  public let type: String
  public let featureId: String
  public let description: String

  private enum CodingKeys: String, CodingKey {
    case type, description
    case featureId = "feature_id"
  }
}
