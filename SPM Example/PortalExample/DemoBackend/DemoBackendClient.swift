//
//  DemoBackendClient.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import PortalSwift

/// The demo backend creates a Portal client for each user and hands the app its API key. In your
/// product this is your own server.
struct DemoBackendClient: DemoBackend {
  let baseURL: String
  /// `nil` when the build has no key for this environment.
  let apiKey: String?
  var requests: PortalRequestsProtocol = PortalRequests()

  func signUp(username: String, isAccountAbstracted: Bool) async throws -> UserResult {
    struct Body: Codable {
      let username: String
      let isAccountAbstracted: Bool?
    }
    return try await post("/mobile/signup", Body(username: username, isAccountAbstracted: isAccountAbstracted ? true : nil))
  }

  func signIn(username: String) async throws -> UserResult {
    try await post("/mobile/login", ["username": username])
  }

  /// The session proves whose client it is.
  func register(_ client: ClientRegistrationRequest, session token: String) async throws -> String {
    let registered: ClientRegistrationResponse = try await send(
      "/clients/register", .post, payload: client, headers: ["Authorization": "Bearer \(token)"]
    )
    guard let id = normalizeExchangeUserId(registered.exchangeUserId) else { throw DemoBackendError.noUserID }
    return id
  }

  func get<Response: Decodable>(_ path: String) async throws -> Response {
    try await send(path, .get, payload: nil)
  }

  func post<Response: Decodable>(_ path: String, _ body: any Codable) async throws -> Response {
    try await send(path, .post, payload: body)
  }

  private func send<Response: Decodable>(
    _ path: String, _ method: HttpMethod, payload: (any Codable)?, headers: [String: String] = [:]
  ) async throws -> Response {
    guard let apiKey else { throw DemoBackendError.notConfigured }
    guard let url = URL(string: baseURL + path) else { throw URLError(.badURL) }

    let request = PortalAPIRequest(url: url, method: method, payload: payload)
    request.headers["x-api-key"] = apiKey
    request.headers.merge(headers) { $1 }
    do {
      return try await requests.execute(request: request, mappingInResponse: Response.self)
    } catch let PortalRequestsError.clientError(message, _) where message.hasPrefix("403") {
      throw DemoBackendError.refused
    }
  }
}

enum DemoBackendError: LocalizedError {
  case notConfigured
  case refused
  case noUserID

  var errorDescription: String? {
    switch self {
    case .notConfigured: return "This build has no key for the demo backend. Add it to Secrets.xcconfig."
    case .refused: return "The demo backend refused this network (403). Connect to the VPN and try again."
    case .noUserID: return "The demo backend didn't say which user it made"
    }
  }
}

/// What the app needs from the demo backend. Tests replace it with a fake.
protocol DemoBackend {
  func signUp(username: String, isAccountAbstracted: Bool) async throws -> UserResult
  func signIn(username: String) async throws -> UserResult
  /// Tells the backend about a user who signed in with Portal, and returns its ID for them.
  func register(_ client: ClientRegistrationRequest, session token: String) async throws -> String
}
