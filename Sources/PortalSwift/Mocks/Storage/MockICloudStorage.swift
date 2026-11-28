//
//  MockICloudStorage.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import Foundation

public class MockICloudStorage: ICloudStorage {
  // Async decrypt implementation
  public func decrypt(_: String, withKey _: String) async throws -> String {
    return try MockConstants.mockMpcShareString
  }

  // Async delete implementation
  override public func delete() async throws -> Bool {
    return true
  }

  // Async encrypt implementation
  public func encrypt(_: String) async throws -> EncryptData {
    return MockConstants.mockEncryptData
  }

  // Async read implementation
  override public func read() async throws -> String {
    return try MockConstants.mockMpcShareString
  }

  // Async write implementation
  override public func write(_: String) async throws -> Bool {
    return true
  }

  override public func validateOperations() async throws -> Bool {
    return true
  }

  // Labelled backup keys are not stored by the mock.
  override public func write(_: String, backupSharePairIds _: [String]) async throws -> Bool {
    return true
  }

  // Reads the single mock key instead of the key-value store.
  override public func readFirstMatchingKey(
    backupSharePairIds _: [String],
    matches: (String) async throws -> Bool
  ) async throws -> String? {
    let key = try await read()
    return try await matches(key) ? key : nil
  }

  override public func promoteBackupKey(backupSharePairIds _: [String]) async throws {}

  override public func deleteBackupKeys(backupSharePairIds _: [String]) async throws {}
}
