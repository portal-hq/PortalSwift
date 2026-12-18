//
//  PortalApi.swift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import AnyCodable
import Foundation

public protocol PortalApiProtocol: AnyObject {
  var client: ClientResponse? { get async throws }
  var yieldxyz: PortalYieldXyzApiProtocol { get }
  var yieldxyzPerps: PortalYieldXyzPerpsApiProtocol { get }
  var yieldxyzBorrow: PortalYieldXyzBorrowApiProtocol { get }
  var agg: PortalAggApiProtocol { get }
  var lifi: PortalLifiTradingApiProtocol { get }
  var zeroX: PortalZeroXTradingApiProtocol { get }
  var hypernative: PortalHypernativeApiProtocol { get }
  var blockaid: PortalBlockaidApiProtocol { get }
  var delegations: PortalDelegationsApiProtocol { get }
  var evmAccountType: PortalEvmAccountTypeApiProtocol { get }
  var noah: PortalNoahApiProtocol { get }
  var meld: PortalMeldApiProtocol { get }

  func eject(traceId: String?) async throws -> String
  func fund(chainId: String, params: FundParams) async throws -> FundResponse
  func getClient(traceId: String?) async throws -> ClientResponse
  func getClientCipherText(_ backupSharePairId: String, traceId: String?) async throws -> String
  func getQuote(_ swapsApiKey: String, withArgs: QuoteArgs, forChainId: String?) async throws -> Quote
  func getNftAssets(_ chainId: String) async throws -> [NftAsset]
  func getSharePairs(_ type: PortalSharePairType, walletId: String) async throws -> [FetchedSharePair]
  func getSources(_ swapsApiKey: String, forChainId: String) async throws -> [String: String]
  func getTransactions(_ chainId: String, limit: Int?, offset: Int?, order: TransactionOrder?) async throws -> [FetchedTransaction]
  func identify(_ traits: [String: AnyCodable]) async throws -> MetricsResponse
  func prepareEject(_ walletId: String, _ backupMethod: BackupMethods, traceId: String?) async throws -> String
  func generatePreGeneratedShares(metadataStr: String, traceId: String?) async throws -> GenerateApiResponse
  func refreshClient(traceId: String?) async throws
  func updateShareStatus(_ type: PortalSharePairType, status: SharePairUpdateStatus, sharePairIds: [String], traceId: String?) async throws
  func storeClientCipherText(_ backupSharePairId: String, cipherText: String, traceId: String?) async throws -> Bool
  func track(_ event: String, withProperties: [String: AnyCodable]) async throws -> MetricsResponse
  func evaluateTransaction(chainId: String, transaction: EvaluateTransactionParam, operationType: EvaluateTransactionOperationType?) async throws -> BlockaidValidateTrxRes
  func buildEip155Transaction(chainId: String, params: BuildTransactionParam, traceId: String?) async throws -> BuildEip115TransactionResponse
  func buildSolanaTransaction(chainId: String, params: BuildTransactionParam, traceId: String?) async throws -> BuildSolanaTransactionResponse
  func buildBitcoinP2wpkhTransaction(chainId: String, params: BuildTransactionParam, traceId: String?) async throws -> BuildBitcoinP2wpkhTransactionResponse
  func broadcastBitcoinP2wpkhTransaction(chainId: String, params: BroadcastParam, traceId: String?) async throws -> BroadcastBitcoinP2wpkhTransactionResponse
  func getAssets(_ chainId: String) async throws -> AssetsResponse
  func getTransactionDetails(chain: String, signature: String) async throws -> GetTransactionDetailsResponse
  func getWalletCapabilities(traceId: String?) async throws -> WalletCapabilitiesResponse
  /// The client's Passkey PRF credential record, or `nil` when the client has not enrolled one.
  func getPasskeyPrfCredential(traceId: String?) async throws -> PasskeyPrfCredential?
  /// Stores the client's Passkey PRF credential record and returns the record Portal holds.
  func storePasskeyPrfCredential(_ credential: PasskeyPrfCredential, traceId: String?) async throws -> PasskeyPrfCredential

  // deprecated functions
  @available(*, deprecated, message: "This function has been moved to 'Portal'. Please use 'Portal.getBalances()' instead.") // this func need to be private thats why we deprecate it to move it to private later
  func getBalances(_ chainId: String) async throws -> [FetchedBalance]
  @available(*, deprecated, renamed: "evaluateTransaction", message: "Please use 'Portal.evaluateTransaction()' instead.")
  func simulateTransaction(_ transaction: Any, withChainId: String) async throws -> SimulatedTransaction
  @available(*, deprecated, renamed: "getClient", message: "Please use the async/await implementation of getClient().")
  func getClient(completion: @escaping (Result<ClientResponse>) -> Void) throws
  @available(*, deprecated, renamed: "getQuote", message: "Please use the async/await implementation of getQuote().")
  func getQuote(_ swapsApiKey: String, _ args: QuoteArgs, _ forChainId: String?, completion: @escaping (Result<Quote>) -> Void) throws
  @available(*, deprecated, renamed: "getSources", message: "Please use the async/await implementation of getSources().")
  func getSources(swapsApiKey: String, completion: @escaping (Result<[String: String]>) -> Void) throws
  @available(*, deprecated, renamed: "getTransactions", message: "Please use the async/await implementation of getTransactions().")
  func getTransactions(limit: Int?, offset: Int?, order: GetTransactionsOrder?, chainId: Int?, completion: @escaping (Result<[FetchedTransaction]>) -> Void) throws
  @available(*, deprecated, message: "This function has been moved to 'Portal'. Please use 'Portal.getBalances()' instead.")
  func getBalances(completion: @escaping (Result<[FetchedBalance]>) -> Void) throws
  @available(*, deprecated, renamed: "evaluateTransaction", message: "Please use 'Portal.evaluateTransaction()' instead.")
  func simulateTransaction(transaction: SimulateTransactionParam, completion: @escaping (Result<SimulatedTransaction>) -> Void) throws
  @available(*, deprecated, renamed: "eject", message: "Please use the async/await implementation of eject().")
  func ejectClient(completion: @escaping (Result<String>) -> Void) throws
  @available(*, deprecated, renamed: "updateShareStatus", message: "Please use the async/await implementation of updateShareStatus().")
  func storedClientBackupShare(success: Bool, backupMethod: BackupMethods.RawValue, completion: @escaping (Result<String>) -> Void) throws
  @available(*, deprecated, renamed: "getSharePairs", message: "Please use the async/await implementation of getSharePairs().")
  func getBackupShareMetadata(completion: @escaping (Result<[FetchedSharePair]>) -> Void) throws
  @available(*, deprecated, renamed: "getSharePairs", message: "Please use the async/await implementation of getSharePairs().")
  func getSigningShareMetadata(completion: @escaping (Result<[FetchedSharePair]>) -> Void) throws
}

/// Backward-compatible convenience overloads.
///
/// Several API requirements carry an optional `traceId` so high-level operations
/// (e.g. `sendAsset`, MPC generate/backup/recover) can share a single
/// `X-Portal-Trace-Id` across their requests. These overloads preserve the original
/// call shapes (without `traceId`) so existing callers continue to compile unchanged.
public extension PortalApiProtocol {
  func eject() async throws -> String {
    try await eject(traceId: nil)
  }

  func getClient() async throws -> ClientResponse {
    try await getClient(traceId: nil)
  }

  func getClientCipherText(_ backupSharePairId: String) async throws -> String {
    try await getClientCipherText(backupSharePairId, traceId: nil)
  }

  func prepareEject(_ walletId: String, _ backupMethod: BackupMethods) async throws -> String {
    try await prepareEject(walletId, backupMethod, traceId: nil)
  }

  func generatePreGeneratedShares(metadataStr: String) async throws -> GenerateApiResponse {
    try await generatePreGeneratedShares(metadataStr: metadataStr, traceId: nil)
  }

  func refreshClient() async throws {
    try await refreshClient(traceId: nil)
  }

  func updateShareStatus(_ type: PortalSharePairType, status: SharePairUpdateStatus, sharePairIds: [String]) async throws {
    try await updateShareStatus(type, status: status, sharePairIds: sharePairIds, traceId: nil)
  }

  func storeClientCipherText(_ backupSharePairId: String, cipherText: String) async throws -> Bool {
    try await storeClientCipherText(backupSharePairId, cipherText: cipherText, traceId: nil)
  }

  func getWalletCapabilities() async throws -> WalletCapabilitiesResponse {
    try await getWalletCapabilities(traceId: nil)
  }

  /// Default for conformers written before Passkey PRF existed, so adding the requirement does
  /// not break them. `PortalApi` implements it.
  func getPasskeyPrfCredential(traceId _: String?) async throws -> PasskeyPrfCredential? {
    throw PasskeyPrfStorageError.apiUnsupported
  }

  /// Default for conformers written before Passkey PRF existed. `PortalApi` implements it.
  func storePasskeyPrfCredential(_: PasskeyPrfCredential, traceId _: String?) async throws -> PasskeyPrfCredential {
    throw PasskeyPrfStorageError.apiUnsupported
  }

  func buildEip155Transaction(chainId: String, params: BuildTransactionParam) async throws -> BuildEip115TransactionResponse {
    try await buildEip155Transaction(chainId: chainId, params: params, traceId: nil)
  }

  func buildSolanaTransaction(chainId: String, params: BuildTransactionParam) async throws -> BuildSolanaTransactionResponse {
    try await buildSolanaTransaction(chainId: chainId, params: params, traceId: nil)
  }

  func buildBitcoinP2wpkhTransaction(chainId: String, params: BuildTransactionParam) async throws -> BuildBitcoinP2wpkhTransactionResponse {
    try await buildBitcoinP2wpkhTransaction(chainId: chainId, params: params, traceId: nil)
  }

  func broadcastBitcoinP2wpkhTransaction(chainId: String, params: BroadcastParam) async throws -> BroadcastBitcoinP2wpkhTransactionResponse {
    try await broadcastBitcoinP2wpkhTransaction(chainId: chainId, params: params, traceId: nil)
  }
}

/// The ThreadSafeClientWrapper is just a thread-safe actor to consume the ClientResponse class, we need to refactor that later.
private actor ThreadSafeClientWrapper {
  private var _client: ClientResponse?

  func getOrCreateClient(creation: @escaping () async throws -> ClientResponse) async throws -> ClientResponse {
    if let client = _client {
      return client
    }
    let newClient = try await creation()
    _client = newClient
    return newClient
  }

  func set(client: ClientResponse) {
    _client = client
  }
}

/// The class to interface with Portal's REST API.
public class PortalApi: PortalApiProtocol {
  private let _clientStorage = ThreadSafeClientWrapper()
  /// The credential every request resolves its bearer from, per call and never cached, so a
  /// session rotated or invalidated underneath this instance is honoured on the next request.
  /// Internal (not private) so tests can assert which credential an instance was built with.
  let credentials: PortalCredentials
  private var baseUrl: String
  private let enclaveMPCHost: String
  private let decoder = JSONDecoder()
  /// The legacy synchronous transport behind `storedClientBackupShare`. Settable within the
  /// module so tests can drive that path with a stub completing `HttpError.unauthorized`.
  var httpRequests: HttpRequester
  private let logger = PortalLogger.shared
  /// The async transport shared with the eight lazy sub-APIs. Internal so tests can verify the
  /// 401 hook was installed on it.
  let requests: PortalRequestsProtocol
  private let featureFlags: FeatureFlags?

  private var address: String? {
    self.provider?.address
  }

  private var chainId: Int? {
    self.provider?.chainId
  }

  public var client: ClientResponse? {
    get async throws {
      try await _clientStorage.getOrCreateClient {
        try await self.getClient()
      }
    }
  }

  /// Access to Yield.xyz integration functionality.
  public lazy var yieldxyz: PortalYieldXyzApiProtocol = PortalYieldXyzApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to Yield.xyz Perps integration functionality.
  public lazy var yieldxyzPerps: PortalYieldXyzPerpsApiProtocol = PortalYieldXyzPerpsApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to Yield.xyz Borrow integration functionality.
  public lazy var yieldxyzBorrow: PortalYieldXyzBorrowApiProtocol = PortalYieldXyzBorrowApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to the Agg prediction-markets integration: one method per route.
  public lazy var agg: PortalAggApiProtocol = PortalAggApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to Lifi trading integration functionality.
  public lazy var lifi: PortalLifiTradingApiProtocol = PortalLifiTradingApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to 0x trading integration functionality.
  public lazy var zeroX: PortalZeroXTradingApiProtocol = PortalZeroXTradingApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to Hypernative security API functionality.
  public lazy var hypernative: PortalHypernativeApiProtocol = PortalHypernativeApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to Blockaid security API functionality.
  public lazy var blockaid: PortalBlockaidApiProtocol = PortalBlockaidApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to Delegations API functionality.
  public lazy var delegations: PortalDelegationsApiProtocol = PortalDelegationsApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to EVM Account Type API functionality.
  public lazy var evmAccountType: PortalEvmAccountTypeApiProtocol = PortalEvmAccountTypeApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to Noah ramps integration functionality.
  public lazy var noah: PortalNoahApiProtocol = PortalNoahApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  /// Access to Meld ramps integration functionality.
  public lazy var meld: PortalMeldApiProtocol = PortalMeldApi(
    credentials: self.credentials,
    apiHost: self.baseUrl.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""),
    requests: self.requests
  )

  public weak var provider: PortalProviderProtocol?

  /// Create an instance of a PortalApi class.
  ///
  /// The credential is resolved again on every request and never at construction, so a session
  /// that rotates or is invalidated underneath a long-lived `PortalApi` takes effect on the very
  /// next call. Construction also wires the transport's 401 hook to `credentials` — only when the
  /// transport reports 401s and nobody has wired it yet — which is how a rejected session gets
  /// invalidated and the host notified without per-endpoint handling.
  /// - Parameters:
  ///   - credentials: The credential presented as the bearer on every Portal request: a
  ///     `StaticCredentials` wrapping a Client API Key, or a session obtained through `PortalAuth`.
  ///   - apiHost: (optional) The Portal API hostname.
  ///   - enclaveMPCHost: (optional) The enclave MPC hostname used for pre-generated shares.
  ///   - provider: The PortalProvider instance to use for stateful Provider info (chainId, address)
  ///   - featureFlags: (optional) Feature flags forwarded on the legacy backup-share status call.
  ///   - requests: (optional) The transport to use; defaults to a fresh `PortalRequests`.
  public init(
    credentials: PortalCredentials,
    apiHost: String = "api.portalhq.io",
    enclaveMPCHost: String = "mpc-client.portalhq.io",
    provider: PortalProviderProtocol? = nil,
    featureFlags: FeatureFlags? = nil,
    requests: PortalRequestsProtocol? = nil
  ) {
    self.credentials = credentials
    self.baseUrl = apiHost.starts(with: "localhost") ? "http://\(apiHost)" : "https://\(apiHost)"
    self.enclaveMPCHost = enclaveMPCHost
    self.featureFlags = featureFlags
    // The configured hosts are Portal-owned for the credential, 401 and trace gates (see
    // `PortalOwnedHosts`); a directly-constructed `PortalApi` gets the same treatment as one
    // built by `Portal`.
    PortalOwnedHosts.register(apiHost, enclaveMPCHost)
    self.provider = provider
    self.requests = requests ?? PortalRequests()
    self.httpRequests = HttpRequester(baseUrl: self.baseUrl)

    PortalCredentialSupport.installUnauthorizedHook(on: self.requests, for: credentials, context: "PortalApi")
  }

  /// Create an instance of a PortalApi class from a Client API Key.
  ///
  /// Kept as a convenience so existing integrations compile unchanged; the key is wrapped in
  /// `StaticCredentials` and everything else follows the credentials path. A blank key is not
  /// rejected here because this initializer cannot throw: it fails on first use with
  /// `PortalCredentialError.unavailable` instead of sending an empty bearer.
  /// - Parameters:
  ///   - apiKey: The Client API key. You can create one using Portal's REST API.
  ///   - apiHost: (optional) The Portal API hostname.
  ///   - provider: The PortalProvider instance to use for stateful Provider info (chainId, address)
  @available(*, deprecated, message: "Use init(credentials:) instead; wrap a Client API Key in StaticCredentials(apiKey) or pass a PortalAuth session.")
  public convenience init(
    apiKey: String,
    apiHost: String = "api.portalhq.io",
    enclaveMPCHost: String = "mpc-client.portalhq.io",
    provider: PortalProviderProtocol? = nil,
    featureFlags: FeatureFlags? = nil,
    requests: PortalRequestsProtocol? = nil
  ) {
    self.init(
      credentials: StaticCredentials(apiKey),
      apiHost: apiHost,
      enclaveMPCHost: enclaveMPCHost,
      provider: provider,
      featureFlags: featureFlags,
      requests: requests
    )
  }

  /// Test seam: the credentials initializer plus an injected legacy `HttpRequester`, so the
  /// synchronous `storedClientBackupShare` path can be driven by a stub that completes with a
  /// chosen `HttpError` without touching the network. `httpRequests` has no default on purpose so
  /// this overload never competes with the public initializer.
  convenience init(
    credentials: PortalCredentials,
    apiHost: String = "api.portalhq.io",
    enclaveMPCHost: String = "mpc-client.portalhq.io",
    provider: PortalProviderProtocol? = nil,
    featureFlags: FeatureFlags? = nil,
    requests: PortalRequestsProtocol? = nil,
    httpRequests: HttpRequester?
  ) {
    self.init(
      credentials: credentials,
      apiHost: apiHost,
      enclaveMPCHost: enclaveMPCHost,
      provider: provider,
      featureFlags: featureFlags,
      requests: requests
    )
    if let httpRequests {
      self.httpRequests = httpRequests
    }
  }

  /*******************************************
   * Public functions
   *******************************************/

  public func eject(traceId: String? = nil) async throws -> String {
    let traceId = traceId ?? generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/eject") {
      do {
        let body: [String: String] = [
          "clientPlatform": "NATIVE_IOS",
          "clientPlatformVersion": SDK_VERSION
        ]

        // The body is returned as is, so an error envelope would otherwise read as an acknowledged eject.
        let ejectData = try await post(url, andPayload: body, traceId: traceId, errorEnvelope: .reject, mappingInResponse: Data.self)
        guard let ejectResponse = String(data: ejectData, encoding: .utf8) else {
          throw PortalApiError.unableToReadStringResponse
        }

        return ejectResponse
      } catch {
        self.logger.error("PortalApi.eject() - Unable to eject: \(error.localizedDescription)")
        throw error
      }
    }

    self.logger.error("PortalApi.eject() - Unable to build request URL.")
    throw URLError(.badURL)
  }

  @available(*, deprecated, message: "This function has been moved to 'Portal'. Please use 'Portal.getBalances()' instead.") // this func need to be private thats why we deprecate it to move it to private later
  public func getBalances(_ chainId: String) async throws -> [FetchedBalance] {
    let traceId = generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/balances?chainId=\(chainId)") {
      do {
        let balancesResponse = try await get(url, traceId: traceId, errorEnvelope: .reject, mappingInResponse: [FetchedBalance].self)

        return balancesResponse
      } catch {
        self.logger.error("PortalApi.getBalances() - Unable to get balances: \(error.localizedDescription)")
        throw error
      }
    }

    self.logger.error("PortalApi.getBalances() - Unable to build request URL.")
    throw URLError(.badURL)
  }

  /// Retrieve the client by API key.
  /// - Parameters:
  ///   - traceId: Optional trace ID forwarded as the `X-Portal-Trace-Id` header.
  /// - Returns: ClientResponse
  public func getClient(traceId: String? = nil) async throws -> ClientResponse {
    let traceId = traceId ?? generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me") {
      do {
        let clientResponse = try await get(url, traceId: traceId, errorEnvelope: .reject, mappingInResponse: ClientResponse.self)

        return clientResponse
      } catch {
        throw error
      }
    }

    throw URLError(.badURL)
  }

  public func getAssets(_ chainId: String) async throws -> AssetsResponse {
    let traceId = generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/chains/\(chainId)/assets") {
      do {
        let assets = try await get(url, traceId: traceId, errorEnvelope: .reject, mappingInResponse: AssetsResponse.self)

        return assets
      } catch {
        self.logger.error("PortalApi.getAssets() - Unable to fetch Assets: \(error.localizedDescription)")
        throw error
      }
    }

    self.logger.error("PortalApi.getAssets() - Unable to build request URL.")
    throw URLError(.badURL)
  }

  public func getClientCipherText(_ backupSharePairId: String, traceId: String? = nil) async throws -> String {
    let traceId = traceId ?? generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/backup-share-pairs/\(backupSharePairId)/cipher-text") {
      do {
        let response = try await get(url, traceId: traceId, errorEnvelope: .reject, mappingInResponse: ClientCipherTextResponse.self)

        return response.cipherText
      } catch {
        throw error
      }
    }

    throw URLError(.badURL)
  }

  /// Reads the client's Passkey PRF credential record. A 404 means the client has not enrolled
  /// one and is returned as `nil`; the record is unwrapped from Portal's `{ data, metadata }`
  /// envelope.
  public func getPasskeyPrfCredential(traceId: String? = nil) async throws -> PasskeyPrfCredential? {
    let traceId = traceId ?? generateTraceId()
    guard let url = URL(string: "\(baseUrl)\(Self.passkeyPrfCredentialPath)") else {
      throw URLError(.badURL)
    }

    do {
      let response = try await get(url, traceId: traceId, errorEnvelope: .reject, mappingInResponse: PasskeyPrfCredentialEnvelope.self)
      return response.data
    } catch let error as PortalRequestsError where error.statusCode == 404 {
      // Not having enrolled yet is an answer, not a failure.
      return nil
    }
  }

  /// Stores the client's Passkey PRF credential record. The record is write-once: the PUT is
  /// idempotent for the same credential and answers 409 when a different one is already stored.
  public func storePasskeyPrfCredential(_ credential: PasskeyPrfCredential, traceId: String? = nil) async throws -> PasskeyPrfCredential {
    let traceId = traceId ?? generateTraceId()
    guard let url = URL(string: "\(baseUrl)\(Self.passkeyPrfCredentialPath)") else {
      throw URLError(.badURL)
    }

    let response = try await put(url, andPayload: credential, traceId: traceId, errorEnvelope: .reject, mappingInResponse: PasskeyPrfCredentialEnvelope.self)
    return response.data
  }

  static let passkeyPrfCredentialPath = "/api/v3/clients/me/passkey-prf-credential"

  public func getSources(_ swapsApiKey: String, forChainId: String) async throws -> [String: String] {
    let traceId = generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/swaps/sources") {
      let payload = ["apiKey": swapsApiKey, "chainId": forChainId]
      let response = try await post(url, andPayload: payload, traceId: traceId, errorEnvelope: .reject, mappingInResponse: [String: String].self)

      return response
    }

    throw URLError(.badURL)
  }

  public func getQuote(_ swapsApiKey: String, withArgs: QuoteArgs, forChainId: String? = nil) async throws -> Quote {
    let traceId = generateTraceId()
    let chainId = forChainId != nil ? forChainId : "eip155:\(self.chainId ?? 1)"

    if let url = URL(string: "\(baseUrl)/api/v3/swaps/quote") {
      // Build the request body
      var body = withArgs.toDictionary()

      // Append Portal-provided values
      body["address"] = AnyCodable(self.address)
      body["apiKey"] = AnyCodable(swapsApiKey)
      body["chainId"] = AnyCodable(chainId)

      let response = try await post(url, andPayload: body, traceId: traceId, errorEnvelope: .reject, mappingInResponse: Quote.self)

      return response
    }

    throw URLError(.badURL)
  }

  public func getNftAssets(_ chainId: String) async throws -> [NftAsset] {
    let traceId = generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/chains/\(chainId)/assets/nfts") {
      do {
        let nfts = try await get(url, traceId: traceId, errorEnvelope: .reject, mappingInResponse: [NftAsset].self)

        return nfts
      } catch {
        self.logger.error("PortalApi.getNftAssets() - Unable to fetch NFT Assets: \(error.localizedDescription)")
        throw error
      }
    }

    self.logger.error("PortalApi.getNftAssets() - Unable to build request URL.")
    throw URLError(.badURL)
  }

  public func getSharePairs(_ type: PortalSharePairType, walletId: String) async throws -> [FetchedSharePair] {
    let traceId = generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/wallets/\(walletId)/\(type)-share-pairs") {
      do {
        let sharePairs = try await get(url, traceId: traceId, errorEnvelope: .reject, mappingInResponse: [FetchedSharePair].self)

        return sharePairs
      } catch {
        self.logger.error("PortalApi.getSharePairs() - Unable to fetch \(type) share pairs: \(error.localizedDescription)")
        throw error
      }
    }

    self.logger.error("PortalApi.getSharePairs() - Unable to build request URL.")
    throw URLError(.badURL)
  }

  public func getTransactions(
    _ chainId: String,
    limit: Int? = nil,
    offset: Int? = nil,
    order: TransactionOrder? = nil
  ) async throws -> [FetchedTransaction] {
    var requestUrlString = "\(baseUrl)/api/v3/clients/me/transactions?chainId=\(chainId)"

    var queryParams: [String] = []

    if let limit {
      queryParams.append("limit=\(limit)")
    }
    if let offset {
      queryParams.append("offset=\(offset)")
    }
    if let order {
      queryParams.append("order=\(order)")
    }

    // Add the combined query parameters to the path
    if !queryParams.isEmpty {
      requestUrlString += "&" + queryParams.joined(separator: "&")
    }

    let traceId = generateTraceId()
    if let url = URL(string: requestUrlString) {
      do {
        let transactions = try await get(url, traceId: traceId, errorEnvelope: .reject, mappingInResponse: [FetchedTransaction].self)

        return transactions
      } catch {
        self.logger.error("PortalApi.getTransactions() - Unable to fetch transactions: \(error.localizedDescription)")
        throw error
      }
    }

    self.logger.error("PortalApi.getTransactions() - Unable to build request URL.")
    throw URLError(.badURL)
  }

  public func getTransactionDetails(chain: String, signature: String) async throws -> GetTransactionDetailsResponse {
    guard let encodedChain = chain.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
          let encodedSignature = signature.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
          let url = URL(string: "\(baseUrl)/api/v3/clients/me/chains/\(encodedChain)/transactions/\(encodedSignature)")
    else {
      self.logger.error("PortalApi.getTransactionDetails() - Unable to build request URL.")
      throw URLError(.badURL)
    }

    let traceId = generateTraceId()
    do {
      return try await get(url, traceId: traceId, errorEnvelope: .reject, mappingInResponse: GetTransactionDetailsResponse.self)
    } catch {
      self.logger.error("PortalApi.getTransactionDetails() - Error: \(error.localizedDescription)")
      throw error
    }
  }

  public func identify(_ traits: [String: AnyCodable] = [:]) async throws -> MetricsResponse {
    let traceId = generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v1/analytics/identify") {
      let response = try await post(url, andPayload: ["traits": traits], traceId: traceId, errorEnvelope: .reject, mappingInResponse: MetricsResponse.self)

      return response
    }

    throw URLError(.badURL)
  }

  public func prepareEject(_ walletId: String, _ backupMethod: BackupMethods, traceId: String? = nil) async throws -> String {
    let traceId = traceId ?? generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/wallets/\(walletId)/prepare-eject") {
      let prepareEjectResponse = try await post(url, andPayload: ["backupMethod": backupMethod.rawValue], traceId: traceId, errorEnvelope: .reject, mappingInResponse: PrepareEjectResponse.self)

      return prepareEjectResponse.share
    }

    throw URLError(.badURL)
  }

  public func refreshClient(traceId: String? = nil) async throws {
    do {
      try await _clientStorage.set(client: self.getClient(traceId: traceId))

      return
    } catch {
      self.logger.error("PortalApi.refreshClient() - Unable to refresh client: \(error.localizedDescription)")
      throw error
    }
  }

  /// Evaluate a transaction for the client.
  /// - Parameters:
  ///   - to: The recipient address.
  ///   - value: (Optional) The transaction "value" parameter.
  ///   - data: (Optional) The transaction "data" parameter.
  ///   - maxFeePerGas: (Optional) The transaction "maxFeePerGas" parameter.
  ///   - maxPriorityFeePerGas: (Optional) The transaction "maxPriorityFeePerGas" parameter.
  ///   - gas: (Optional) The transaction "gas" parameter.
  ///   - gasPrice: (Optional) The transaction "gasPrice" parameter.
  /// - Returns: BlockaidValidateTrxRes.
  public func evaluateTransaction(
    chainId: String,
    transaction: EvaluateTransactionParam,
    operationType: EvaluateTransactionOperationType? = nil
  ) async throws -> BlockaidValidateTrxRes {
    guard let chainId = chainId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
      throw PortalApiError.unableToEncodeData
    }
    let traceId = generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/evaluate-transaction?chainId=\(chainId)") {
      do {
        var payload = transaction.toDictionary()
        if let operationType {
          payload["operationType"] = operationType.rawValue
        }
        let response = try await post(url, andPayload: payload, traceId: traceId, errorEnvelope: .reject, mappingInResponse: BlockaidValidateTrxRes.self)

        return response
      } catch {
        self.logger.error("PortalApi.evaluateTransaction() - Unable to evaluate transaction: \(error.localizedDescription)")
        throw error
      }
    } else {
      self.logger.error("PortalApi.evaluateTransaction() - Unable to build request URL.")
      throw URLError(.badURL)
    }
  }

  public func storeClientCipherText(_ backupSharePairId: String, cipherText: String, traceId: String? = nil) async throws -> Bool {
    let traceId = traceId ?? generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/backup-share-pairs/\(backupSharePairId)") {
      do {
        let payload = AnyCodable([
          "clientCipherText": cipherText
        ])
        try await patch(url, andPayload: payload, traceId: traceId, errorEnvelope: .reject, mappingInResponse: Data.self)

        return true
      } catch {
        self.logger.error("PortalApi.storeClientCipherText() - Unable to store client cipherText: \(error.localizedDescription)")
        throw error
      }
    }

    self.logger.error("PortalApi.storeClientCipherText() - Unable to build request URL.")
    throw URLError(.badURL)
  }

  public func track(_ event: String, withProperties: [String: AnyCodable]) async throws -> MetricsResponse {
    let traceId = generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v1/analytics/track") {
      let payload = MetricsTrackRequest(
        event: event,
        properties: withProperties
      )
      let response = try await post(url, andPayload: payload, traceId: traceId, errorEnvelope: .reject, mappingInResponse: MetricsResponse.self)

      return response
    }

    throw URLError(.badURL)
  }

  public func generatePreGeneratedShares(metadataStr: String, traceId: String? = nil) async throws -> GenerateApiResponse {
    let traceId = traceId ?? generateTraceId()
    guard let url = URL(string: "https://\(enclaveMPCHost)/v1/generate") else {
      self.logger.error("PortalApi.generatePreGeneratedShares() - Unable to build request URL.")
      throw URLError(.badURL)
    }

    do {
      let payload = GenerateApiRequest(usePreGenerated: true, metadataStr: metadataStr)
      return try await self.post(url, andPayload: payload, traceId: traceId, errorEnvelope: .decode, mappingInResponse: GenerateApiResponse.self)
    } catch {
      self.logger.error("PortalApi.generatePreGeneratedShares() - Unable to generate pre-generated shares: \(error.localizedDescription)")
      throw error
    }
  }

  public func updateShareStatus(
    _ type: PortalSharePairType,
    status: SharePairUpdateStatus,
    sharePairIds: [String],
    traceId: String? = nil
  ) async throws {
    let traceId = traceId ?? generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/\(type.rawValue)-share-pairs/") {
      do {
        let payload = ShareStatusUpdateRequest(
          backupSharePairIds: type == .backup ? sharePairIds : nil,
          signingSharePairIds: type == .signing ? sharePairIds : nil,
          status: status
        )

        // The body is otherwise ignored, so an error envelope would read as an updated status.
        try await self.patch(url, andPayload: payload, traceId: traceId, errorEnvelope: .reject, mappingInResponse: Data.self)

        return
      } catch {
        self.logger.error("PortalApi.updateShareStatus() - Unable to update share status: \(error.localizedDescription)")
        throw error
      }
    }

    self.logger.error("PortalApi.updateShareStatus() - Unable to build request URL.")
    throw URLError(.badURL)
  }

  public func fund(chainId: String, params: FundParams) async throws -> FundResponse {
    let traceId = generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/fund") {
      let payload = FundRequestBody(amount: params.amount, chainId: chainId, token: params.token)
      let response = try await post(url, andPayload: payload, traceId: traceId, errorEnvelope: .decode, mappingInResponse: FundResponse.self)

      return response
    }

    throw URLError(.badURL)
  }

  public func broadcastBitcoinP2wpkhTransaction(chainId: String, params: BroadcastParam, traceId: String?) async throws -> BroadcastBitcoinP2wpkhTransactionResponse {
    guard chainId.starts(with: "bip122:") else {
      throw PortalApiError.invalidChainId(message: "Invalid chainId: \(chainId). ChainId must start with 'bip122:'")
    }

    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/chains/\(chainId)/assets/send/broadcast-transaction") {
      let response = try await post(url, andPayload: params, traceId: traceId, errorEnvelope: .reject, mappingInResponse: BroadcastBitcoinP2wpkhTransactionResponse.self)

      return response
    }

    throw URLError(.badURL)
  }

  public func buildBitcoinP2wpkhTransaction(chainId: String, params: BuildTransactionParam, traceId: String?) async throws -> BuildBitcoinP2wpkhTransactionResponse {
    guard chainId.starts(with: "bip122:") else {
      throw PortalApiError.invalidChainId(message: "Invalid chainId: \(chainId). ChainId must start with 'bip122:'")
    }

    if let url = getBuildTransactionUrl(chainId: chainId) {
      let response = try await post(url, andPayload: params.toDictionary(), traceId: traceId, errorEnvelope: .decode, mappingInResponse: BuildBitcoinP2wpkhTransactionResponse.self)

      return response
    }

    throw URLError(.badURL)
  }

  public func buildEip155Transaction(chainId: String, params: BuildTransactionParam, traceId: String?) async throws -> BuildEip115TransactionResponse {
    guard chainId.starts(with: "eip155:") else {
      throw PortalApiError.invalidChainId(message: "Invalid chainId: \(chainId). ChainId must start with 'eip155:'")
    }

    if let url = getBuildTransactionUrl(chainId: chainId) {
      let response = try await post(url, andPayload: params.toDictionary(), traceId: traceId, errorEnvelope: .decode, mappingInResponse: BuildEip115TransactionResponse.self)

      return response
    }

    throw URLError(.badURL)
  }

  public func buildSolanaTransaction(chainId: String, params: BuildTransactionParam, traceId: String?) async throws -> BuildSolanaTransactionResponse {
    guard chainId.starts(with: "solana:") else {
      throw PortalApiError.invalidChainId(message: "Invalid chainId: \(chainId). ChainId must start with 'solana:'")
    }

    if let url = getBuildTransactionUrl(chainId: chainId) {
      let response = try await post(url, andPayload: params.toDictionary(), traceId: traceId, errorEnvelope: .decode, mappingInResponse: BuildSolanaTransactionResponse.self)

      return response
    }

    throw URLError(.badURL)
  }

  public func getWalletCapabilities(traceId: String? = nil) async throws -> WalletCapabilitiesResponse {
    let traceId = traceId ?? generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/wallet_getCapabilities") {
      let response = try await get(url, traceId: traceId, errorEnvelope: .reject, mappingInResponse: WalletCapabilitiesResponse.self)

      return response
    }

    throw URLError(.badURL)
  }

  /*******************************************
   * Private functions
   *******************************************/

  /// The end of the URL of the request that builds a `sendAsset` transaction; `PortalSendFailure`
  /// recognises a failed build by it.
  static let buildTransactionPathSuffix = "/assets/send/build-transaction"

  private func getBuildTransactionUrl(chainId: String) -> URL? {
    return URL(string: "\(baseUrl)/api/v3/clients/me/chains/\(chainId)\(Self.buildTransactionPathSuffix)")
  }

  // Every helper resolves the bearer at the moment the request is built — never earlier, never
  // cached — so a rotated session is sent on the next call and a dead one fails here with a
  // `PortalCredentialError` before anything reaches the wire. Callers validate their URL before
  // reaching a helper, so local validation always precedes credential access.

  /// How a helper treats a 2xx whose body is a Portal error envelope (`{"error": ...}`). Every call
  /// names one, so a new endpoint has to decide.
  private enum ErrorEnvelope {
    /// Thrown as `PortalRequestsError.clientError("200 - <body>")`, the error a 4xx raises
    /// (`PortalIntegrationResponse`).
    case reject
    /// Decoded as before. For a response type that declares its own top-level `error` (`fund`,
    /// `simulateTransaction`, the `build*Transaction` calls), or a host other than the Portal API
    /// (the enclave).
    case decode
  }

  @discardableResult
  private func get<ResponseType>(_ url: URL, traceId: String? = nil, errorEnvelope: ErrorEnvelope,
                                 mappingInResponse _: ResponseType.Type) async throws -> ResponseType where ResponseType: Decodable
  {
    let token = try PortalCredentialSupport.resolveToken(self.credentials)
    let portalRequest = PortalAPIRequest(url: url, bearerToken: token, traceId: traceId)
    return try await self.execute(portalRequest, errorEnvelope: errorEnvelope)
  }

  @discardableResult
  private func patch<ResponseType>(_ url: URL, andPayload: Codable, traceId: String? = nil, errorEnvelope: ErrorEnvelope, mappingInResponse _: ResponseType.Type) async throws -> ResponseType where ResponseType: Decodable {
    let token = try PortalCredentialSupport.resolveToken(self.credentials)
    let portalRequest = PortalAPIRequest(url: url, method: .patch, payload: andPayload, bearerToken: token, traceId: traceId)
    return try await self.execute(portalRequest, errorEnvelope: errorEnvelope)
  }

  @discardableResult
  private func put<ResponseType>(_ url: URL, andPayload: Codable, traceId: String? = nil, errorEnvelope: ErrorEnvelope, mappingInResponse _: ResponseType.Type) async throws -> ResponseType where ResponseType: Decodable {
    let token = try PortalCredentialSupport.resolveToken(self.credentials)
    let portalRequest = PortalAPIRequest(url: url, method: .put, payload: andPayload, bearerToken: token, traceId: traceId)
    return try await self.execute(portalRequest, errorEnvelope: errorEnvelope)
  }

  @discardableResult
  private func post<ResponseType>(_ url: URL, andPayload: Codable? = nil, traceId: String? = nil, errorEnvelope: ErrorEnvelope, mappingInResponse _: ResponseType.Type) async throws -> ResponseType where ResponseType: Decodable {
    let token = try PortalCredentialSupport.resolveToken(self.credentials)
    let portalRequest = PortalAPIRequest(url: url, method: .post, payload: andPayload, bearerToken: token, traceId: traceId)
    return try await self.execute(portalRequest, errorEnvelope: errorEnvelope)
  }

  /// Sends `request` and maps its body to `ResponseType`. With `.reject`, the body is fetched raw
  /// and checked for an error envelope first, then mapped as the transport maps it: `Data` as is,
  /// `String` as UTF-8 text, anything else decoded.
  private func execute<ResponseType: Decodable>(_ request: PortalAPIRequest, errorEnvelope: ErrorEnvelope) async throws -> ResponseType {
    switch errorEnvelope {
    case .decode:
      return try await self.requests.execute(request: request, mappingInResponse: ResponseType.self)
    case .reject:
      let data = try await self.requests.execute(request: request, mappingInResponse: Data.self)
      try PortalIntegrationResponse.throwIfErrorEnvelope(data, url: request.url)
      if let data = data as? ResponseType {
        return data
      }
      if ResponseType.self == String.self, let text = (String(data: data, encoding: .utf8) ?? "") as? ResponseType {
        return text
      }
      return try JSONDecoder().decode(ResponseType.self, from: data)
    }
  }

  /*******************************************
   * Deprecated functions
   *******************************************/

  /// Simulates a transaction for the client.
  /// - Parameters:
  ///   - to: The recipient address.
  ///   - value: (Optional) The transacton "value" parameter.
  ///   - data: (Optional) The transacton "data" parameter.
  ///   - maxFeePerGas: (Optional) The transacton "maxFeePerGas" parameter.
  ///   - maxPriorityFeePerGas: (Optional) The transacton "maxPriorityFeePerGas" parameter.
  ///   - gas: (Optional) The transacton "gas" parameter.
  ///   - gasPrice: (Optional) The transacton "gasPrice" parameter.
  /// - Returns: SimulatedTransaction.
  @available(*, deprecated, renamed: "evaluateTransaction", message: "Please use 'Portal.evaluateTransaction()' instead.")
  public func simulateTransaction(_ transaction: Any, withChainId: String) async throws -> SimulatedTransaction {
    guard let chainId = withChainId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
      throw PortalApiError.unableToEncodeData
    }
    let traceId = generateTraceId()
    if let url = URL(string: "\(baseUrl)/api/v3/clients/me/simulate-transaction?chainId=\(chainId)") {
      do {
        let transformedTransaction = AnyCodable(transaction)
        let simulatedTransaction = try await post(url, andPayload: transformedTransaction, traceId: traceId, errorEnvelope: .decode, mappingInResponse: SimulatedTransaction.self)

        return simulatedTransaction
      } catch {
        self.logger.error("PortalApi.simulateTransaction() - Unable to simulate transaction: \(error.localizedDescription)")
        throw error
      }
    }

    self.logger.error("PortalApi.simulateTransaction() - Unable to build request URL.")
    throw URLError(.badURL)
  }

  /// Retrieve the client by API key.
  /// - Parameter completion: The callback that contains the Client.
  /// - Returns: Void.
  @available(*, deprecated, renamed: "getClient", message: "Please use the async/await implementation of getClient().")
  public func getClient(completion: @escaping (Result<ClientResponse>) -> Void) throws {
    Task.init {
      do {
        let client = try await getClient()
        completion(Result(data: client))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  @available(*, deprecated, renamed: "getQuote", message: "Please use the async/await implementation of getQuote().")
  public func getQuote(
    _ swapsApiKey: String,
    _ args: QuoteArgs,
    _ forChainId: String? = nil,
    completion: @escaping (Result<Quote>) -> Void
  ) throws {
    Task {
      do {
        let response = try await getQuote(swapsApiKey, withArgs: args, forChainId: forChainId)
        completion(Result(data: response))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  @available(*, deprecated, renamed: "getSources", message: "Please use the async/await implementation of getSources().")
  public func getSources(swapsApiKey: String, completion: @escaping (Result<[String: String]>) -> Void) throws {
    Task {
      do {
        let response = try await getSources(swapsApiKey, forChainId: "eip155:\(self.chainId ?? 1)")
        completion(Result(data: response))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  /// Retrieve a list of Transactions for the client.
  /// - Parameters:
  ///   - limit: (Optional) The maximum number of transactions to return.
  ///   - offset: (Optional) The number of transactions to skip before starting to return.
  ///   - order: (Optional) Order in which to return the transactions.
  ///   - chainId: (Optional) ID of the chain to retrieve transactions from. Defaults to `self.chainId` if not provided.
  ///   - completion: The callback that contains the list of Transactions.
  /// - Returns: Void.
  @available(*, deprecated, renamed: "getTransactions", message: "Please use the async/await implementation of getTransactions().")
  public func getTransactions(
    limit: Int? = nil,
    offset: Int? = nil,
    order: GetTransactionsOrder? = nil,
    chainId: Int? = nil,
    completion: @escaping (Result<[FetchedTransaction]>) -> Void
  ) throws {
    Task {
      do {
        let transactionsOrder = order == .asc ? TransactionOrder.ASC : TransactionOrder.DESC
        let response = try await getTransactions("eip155:\(chainId ?? self.chainId ?? 1)", limit: limit, offset: offset, order: transactionsOrder)
        completion(Result(data: response))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  /// Retrieve a list of Balances for the client.
  /// - Parameters:
  ///   - completion: The callback that contains the list of Balances.
  /// - Returns: Void.
  @available(*, deprecated, message: "This function has been moved to 'Portal'. Please use 'Portal.getBalances()' instead.")
  public func getBalances(
    completion: @escaping (Result<[FetchedBalance]>) -> Void
  ) throws {
    Task {
      do {
        let response = try await getBalances("eip155:\(self.chainId ?? 1)")
        completion(Result(data: response))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  /// Simulates a transaction for the client.
  /// - Parameters:
  ///   - to: The recipient address.
  ///   - value: (Optional) The transacton "value" parameter.
  ///   - data: (Optional) The transacton "data" parameter.
  ///   - maxFeePerGas: (Optional) The transacton "maxFeePerGas" parameter.
  ///   - maxPriorityFeePerGas: (Optional) The transacton "maxPriorityFeePerGas" parameter.
  ///   - gas: (Optional) The transacton "gas" parameter.
  ///   - gasPrice: (Optional) The transacton "gasPrice" parameter.
  ///   - completion: The callback that contains transaction simulation response.
  /// - Returns: Void.
  @available(*, deprecated, renamed: "evaluateTransaction", message: "Please use 'Portal.evaluateTransaction()' instead.")
  public func simulateTransaction(
    transaction: SimulateTransactionParam,
    completion: @escaping (Result<SimulatedTransaction>) -> Void
  ) throws {
    Task {
      do {
        let simulateTransactionParam = AnyCodable(transaction)
        let response = try await simulateTransaction(simulateTransactionParam, withChainId: "eip155:\(self.chainId ?? 1)")
        completion(Result(data: response))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  /// Updates the client's ejectedAt status.
  /// - Parameters:
  ///   - completion: The callback that contains the response status.
  /// - Returns: Void.
  @available(*, deprecated, renamed: "eject", message: "Please use the async/await implementation of eject().")
  public func ejectClient(completion: @escaping (Result<String>) -> Void) throws {
    Task {
      do {
        let response = try await eject()
        completion(Result(data: response))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  /// Updates the client's wallet backup state to have successfully stored the client backup share with the custodian.
  /// - Parameters:
  ///   - success: Boolean indicating whether the storage operation failed.
  ///   - backupSharePairId: The `backupSharePairId` on the share.
  ///   - completion: The callback that contains the response status.
  /// - Returns: Void.
  @available(*, deprecated, renamed: "updateShareStatus", message: "Please use the async/await implementation of updateShareStatus().")
  public func storedClientBackupShare(
    success: Bool,
    backupMethod: BackupMethods.RawValue,
    completion: @escaping (Result<String>) -> Void
  ) throws {
    // Start with a dictionary containing the always-present keys
    var body: [String: Any] = [
      "backupMethod": "\(backupMethod)",
      "success": success
    ]

    // Conditionally add isMultiBackupEnabled if it's not nil
    if let isMultiBackupEnabled = self.featureFlags?.isMultiBackupEnabled {
      body["isMultiBackupEnabled"] = isMultiBackupEnabled
    }

    // Resolve before building the request so a credential failure surfaces synchronously through
    // the throw, without a wasted round trip; this legacy path has no async error channel.
    let token = try PortalCredentialSupport.resolveToken(self.credentials)
    let credentials = self.credentials

    try self.httpRequests.put(
      path: "/api/v2/clients/me/wallet/stored-client-backup-share",
      body: body,
      headers: [
        "Authorization": "Bearer \(token)",
        PORTAL_TRACE_ID_HEADER: generateTraceId()
      ],
      requestType: HttpRequestType.CustomRequest
    ) { (result: Result<String>) in
      // This path bypasses `PortalRequests` and its hook, so it reports the 401 itself, for the
      // bearer this request carried — a credential that rotated while the request was in flight
      // is not invalidated for the old bearer's rejection, the same rule the hook applies. Report
      // first so the credential is already invalidated when the caller sees the error, then
      // surface the original 401 untouched: the report is bookkeeping, never the outcome.
      if let httpError = result.error as? HttpError, case .unauthorized = httpError {
        PortalCredentialSupport.reportUnauthorizedAndLog(credentials, rejectedToken: token, context: "PortalApi.storedClientBackupShare")
      }

      completion(result)

      self.track(
        event: MetricsEvents.storedClientBackupShare.rawValue,
        properties: ["path": "/api/v2/clients/me/wallet/stored-client-backup-share"]
      )
    }
  }

  /// Retrieve a list of backup share pairs' details for the client.
  /// - Parameter completion: The callback that contains the list of BackupSharePairs' details.
  /// - Returns: Void.
  @available(*, deprecated, renamed: "getSharePairs", message: "Please use the async/await implementation of getSharePairs().")
  public func getBackupShareMetadata(completion: @escaping (Result<[FetchedSharePair]>) -> Void) throws {
    Task {
      do {
        let walletId = try await client?.wallets.first { wallet in
          wallet.curve == .SECP256K1
        }?.id
        let response = try await getSharePairs(.backup, walletId: walletId ?? "NO-WALLET-ID-FOUND")
        completion(Result(data: response))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  /// Retrieve a list of signing share pairs' details for the client.
  /// - Parameter completion: The callback that contains the list of SigningSharePairs' details.
  /// - Returns: Void.
  @available(*, deprecated, renamed: "getSharePairs", message: "Please use the async/await implementation of getSharePairs().")
  public func getSigningShareMetadata(completion: @escaping (Result<[FetchedSharePair]>) -> Void) throws {
    Task {
      do {
        let walletId = try await client?.wallets.first { wallet in
          wallet.curve == .SECP256K1
        }?.id
        let response = try await getSharePairs(.signing, walletId: walletId ?? "NO-WALLET-ID-FOUND")
        completion(Result(data: response))
      } catch {
        completion(Result(error: error))
      }
    }
  }

  @available(*, deprecated, message: "Please use the async/await implementation of track().")
  func track(event: String, properties: [String: String], completion: ((Result<MetricsResponse>) -> Void)? = nil) {
    Task.init {
      do {
        let transformedProperties = properties.mapValues { AnyCodable($0) }
        let response = try await track(event, withProperties: transformedProperties)
        completion?(Result(data: response))
      } catch {
        // The error always reaches a completion when one was supplied. Fire-and-forget callers
        // have nowhere to receive it, so a credential failure is at least logged (by reason only)
        // rather than vanishing as a silent metrics miss.
        if completion == nil, let failure = error as? PortalCredentialError {
          self.logger.debug("PortalApi.track() - Analytics event not sent; reason: \(failure.reason?.rawValue ?? "INVALID_API_KEY")")
        }
        completion?(Result(error: error))
      }
    }
  }
}

public enum PortalApiError: LocalizedError, Equatable {
  case unableToEncodeData
  case unableToReadStringResponse
  case invalidChainId(message: String)
}

public enum SharePairUpdateStatus: String, Codable {
  case STORED_CLIENT
  case STORED_CLIENT_BACKUP_SHARE
  case STORED_CLIENT_BACKUP_SHARE_KEY
}

public enum TransactionOrder: String, Codable {
  case ASC
  case DESC
}
