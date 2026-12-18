//
//  PortalIntegrationResponse.swift
//  PortalSwift
//
//  Created by Ahmed Ragab
//

import Foundation

/// Decodes the body of a successful Portal integration response, after failing a Portal API error
/// envelope.
///
/// The transport throws on a 4xx/5xx, and an integration's 2xx body is `{ "data": ... }`. A 2xx
/// whose body is a JSON object with a non-null top-level `error` is the Portal API answering and
/// rejecting the request, so it is thrown as `PortalRequestsError.clientError("200 - <body>")`,
/// the error a 4xx would raise. The integrations' error types (`MeldApiError.from(_:)`,
/// `AggApiError.from(_:)`, `YieldXyzPerpsApiError.from(_:)`, `YieldXyzBorrowApiError.from(_:)`)
/// then read status 200 and the envelope's `error`, `id` and `details`, and the retry rules see a
/// refusal: neither transient nor ambiguous.
///
/// Like Android's `throwIfErrorResponse`, any non-null `error` counts, whatever its type and
/// whatever else the object carries: `{"error": ""}`, `{"error": false}` and
/// `{"data": {...}, "error": "x"}` all throw.
///
/// Meld, Agg, Blockaid, Perps, Borrow (its transaction lookup included), Delegations, Noah and EVM
/// account type decode through `decode`. `PortalApi` runs `throwIfErrorEnvelope` in its request
/// helpers for every call marked `.reject` (see its `ErrorEnvelope`). Calls that ignore the raw
/// body (the passkey `finish-*` writes to the backup service, `FirebaseStorage`'s encryption-key
/// write) run it too, so an envelope fails them instead of reading as success.
enum PortalIntegrationResponse {
  /// Throws for an error envelope, then decodes `data` as `ResponseType` with a default
  /// `JSONDecoder`, as the transport does.
  static func decode<ResponseType: Decodable>(_: ResponseType.Type, from data: Data, url: URL) throws -> ResponseType {
    try throwIfErrorEnvelope(data, url: url)
    return try JSONDecoder().decode(ResponseType.self, from: data)
  }

  /// Throws `PortalRequestsError.clientError("200 - <body>", url:)` when `data` is a JSON object with
  /// a non-null top-level `error`; returns otherwise, including for a body that is not JSON.
  static func throwIfErrorEnvelope(_ data: Data, url: URL) throws {
    // Only a JSON object can be an envelope; skips parsing arrays and empty bodies.
    guard data.first(where: { !Self.isJsonWhitespace($0) }) == UInt8(ascii: "{"),
          let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let error = object["error"],
          !(error is NSNull)
    else {
      return
    }
    throw PortalRequestsError.clientError("200 - \(String(decoding: data, as: UTF8.self))", url: url.absoluteString)
  }

  private static func isJsonWhitespace(_ byte: UInt8) -> Bool {
    byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
  }
}
