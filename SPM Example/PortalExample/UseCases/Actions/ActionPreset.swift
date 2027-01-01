//
//  ActionPreset.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// A ready-made action for the builder: the values it fills in.
struct ActionPreset {
  let title: String
  /// By the name of the input.
  let inputs: [String: String]

  init(_ title: String, action: String, args: Encodable) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let json = (try? encoder.encode(args)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    self.title = title
    inputs = ["action": action, "args": json]
  }
}

/// Reads the arguments that the user typed. Borrow's arguments leave out a field they don't know, so a
/// typo would build another action than the one the user meant. Here it fails. Perps sends such a
/// field on, and Yield.xyz decides.
func actionArguments<Arguments: Codable>(_ json: String) throws -> Arguments {
  let arguments: Arguments
  do {
    arguments = try JSONDecoder().decode(Arguments.self, from: Data(json.utf8))
  } catch {
    throw WrongArguments(errorDescription: "The arguments must be a JSON object, like {\"marketId\": \"…\"}. \(error.displayMessage)")
  }
  let known = try JSONEncoder().encode(arguments).fieldNames
  let unknown = Data(json.utf8).fieldNames.subtracting(known).sorted()
  guard unknown.isEmpty else {
    throw WrongArguments(errorDescription: "The SDK has no argument named \(unknown.joined(separator: ", "))")
  }
  return arguments
}

struct WrongArguments: LocalizedError {
  let errorDescription: String?
}

private extension Data {
  var fieldNames: Set<String> {
    Set(((try? JSONSerialization.jsonObject(with: self)) as? [String: Any] ?? [:]).keys)
  }
}
