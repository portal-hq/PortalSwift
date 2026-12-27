//
//  AddressesTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import PortalSwift
import XCTest

final class AddressesTests: XCTestCase {
  func test_bitcoin_has_one_address_per_network() throws {
    let addresses = try addresses(from: """
    {
      "eip155": { "address": "0x1", "curve": "SECP256K1" },
      "bip122": { "address": "", "curve": "SECP256K1", "bitcoin": { "p2wpkh": { "mainnet": "bc1q", "testnet": "tb1q" } } }
    }
    """)
    XCTAssertEqual(addresses.map(\.name), ["EVM", "Bitcoin mainnet", "Bitcoin testnet"])
    XCTAssertEqual(addresses.map(\.value), ["0x1", "bc1q", "tb1q"])
  }

  func test_a_family_without_a_wallet_is_left_out() throws {
    XCTAssertTrue(try addresses(from: #"{ "eip155": { "address": "", "curve": "SECP256K1" } }"#).isEmpty)
  }

  private func addresses(from json: String) throws -> [WalletState.Address] {
    try JSONDecoder().decode(ClientResponseMetadataNamespaces.self, from: Data(json.utf8)).addresses
  }
}
