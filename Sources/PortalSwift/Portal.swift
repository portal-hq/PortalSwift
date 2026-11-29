//
//  Portal.swift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.
//

import AnyCodable
import AuthenticationServices
import Foundation

/// The main Portal class.
public final class Portal: PortalProtocol {
  @available(*, deprecated, renamed: "addresses", message: "Please use the async getter for `addresses`")
  public var address: String? {
    self.keychain.legacyAddress
  }

  public var addresses: [PortalNamespace: String?] {
    get async throws {
      try await self.keychain.getAddresses()
    }
  }

  public var client: ClientResponse? {
    get async throws { try await self.api.client }
  }

  public var chainId: Int? {
    self.provider.chainId
  }

  public let api: PortalApiProtocol

  /// The credential this `Portal` authenticates with: a `StaticCredentials` wrapping the
  /// Client API Key for `Portal(_ apiKey:)`, or the `PortalSession` / host credential handed
  /// to `Portal(credentials:)`. Every component under this instance resolves its bearer from
  /// this exact object per call, never from a cached copy, so it is shared by reference with
  /// the provider, API, MPC and connect layers.
  ///
  /// Read the current token with `try credentials.getToken()`; this is the replacement for
  /// the deprecated `apiKey`. It throws `PortalCredentialError.sessionInvalidated` once the
  /// session has been cleared or rejected.
  public let credentials: PortalCredentials

  /// Backing store for the deprecated `apiKey` bridge. A separate stored property lets the
  /// initializers assign it without tripping the deprecation warning meant for hosts.
  private let _apiKey: String

  /// The Client API Key this `Portal` was constructed with, or `""` when it was constructed
  /// with `credentials` — a session token is deliberately never exposed here. Kept only so
  /// existing hosts compile; read `try credentials.getToken()` instead, which is correct for
  /// both constructors.
  @available(*, deprecated, message: "Read the credential through `try credentials.getToken()`. Returns the Client API Key only when Portal was constructed with one, and \"\" when constructed with credentials, so it is not a reliable source of authentication.")
  public var apiKey: String { self._apiKey }

  public let autoApprove: Bool
  public var gatewayConfig: [Int: String] = [:]
  public var provider: PortalProviderProtocol
  public var rpcConfig: [String: String]

  /// Access to yield-related functionality.
  public lazy var yield: Yield = .init(api: self.api, portal: self)

  /// Access to ramps-related (on/off-ramp) functionality.
  public lazy var ramps: Ramps = .init(api: self.api)

  /// Access to trading-related functionality.
  public lazy var trading: Trading = .init(
    api: self.api,
    signAndSendTransaction: { [weak self] transaction, chainId in
      guard let self else {
        throw PortalClassError.clientNotAvailable
      }
      return try await self.signAndSendTransaction(transaction, chainId: chainId)
    },
    waitForConfirmation: { [weak self] txHash, chainId in
      guard let self else {
        throw PortalClassError.clientNotAvailable
      }
      return try await self.waitForTransactionConfirmation(txHash: txHash, chainId: chainId)
    }
  )

  /// The Perps guard against executing one action twice at once. Initialized with the instance,
  /// unlike the lazy `perps`: two threads reading `perps` first at the same time can each build one,
  /// and both must share this guard.
  private let perpsInFlightActions = YieldXyzInFlightActions()

  /// Access to perpetual-futures functionality (Yield.xyz Perps).
  public lazy var perps: Perps = .init(
    api: self.api,
    inFlightActions: self.perpsInFlightActions,
    dependencies: YieldXyzPerpsExecutionDependencies(
      getWalletAddress: { [weak self] in
        guard let self else {
          throw PortalClassError.clientNotAvailable
        }
        return await self.getAddress(YieldXyzPerps.defaultSigningChainId)
      },
      signTypedData: { [weak self] request in
        guard let self else {
          throw PortalClassError.clientNotAvailable
        }
        return try await self.signPerpsTypedData(request)
      },
      signAndSendTransaction: { [weak self] transaction, chainId, idempotencyKey in
        guard let self else {
          throw PortalClassError.clientNotAvailable
        }
        return try await self.signAndSendYieldXyzTransaction(transaction, chainId: chainId, idempotencyKey: idempotencyKey)
      },
      waitForConfirmation: { [weak self] txHash, chainId in
        guard let self else {
          throw PortalClassError.clientNotAvailable
        }
        // Up to 15 minutes, like the other Portal SDKs: a funding leg can wait on a congested chain.
        let result = try await self.waitForTransactionConfirmation(txHash: txHash, chainId: chainId, maxAttempts: 225, waitingInSeconds: 4)
        return result == .confirmed
      },
      isChainConfigured: { [weak self] chainId in
        guard let self else {
          return false
        }
        return await self.getRpcUrl(forChainId: chainId) != nil
      }
    )
  )

  /// The Borrow guard against executing one action twice at once, shared by every `borrow` built for
  /// the same reason as `perpsInFlightActions`.
  private let borrowInFlightActions = YieldXyzInFlightActions()

  /// Access to lending functionality (Yield.xyz Borrow).
  public lazy var borrow: Borrow = .init(
    api: self.api,
    inFlightActions: self.borrowInFlightActions,
    dependencies: YieldXyzBorrowExecutionDependencies(
      getWalletAddress: { [weak self] in
        guard let self else {
          throw PortalClassError.clientNotAvailable
        }
        return await self.getAddress(YieldXyzBorrow.walletChainId)
      },
      signAndSendTransaction: { [weak self] transaction, chainId, idempotencyKey in
        guard let self else {
          throw PortalClassError.clientNotAvailable
        }
        return try await self.signAndSendYieldXyzTransaction(transaction, chainId: chainId, idempotencyKey: idempotencyKey)
      },
      isChainConfigured: { [weak self] chainId in
        guard let self else {
          return false
        }
        return await self.getRpcUrl(forChainId: chainId) != nil
      }
    ),
    // Used only when `api.yieldxyzBorrow` is a custom implementation: `PortalYieldXyzBorrowApi`
    // serves its own lookup, which decodes only what Borrow needs. This one decodes the full
    // `getTransactionDetails` response.
    lookupEvmTransaction: { [weak self] chainId, hash in
      guard let self else {
        throw PortalClassError.clientNotAvailable
      }
      return try await YieldXyzEvmTransactionLookup(self.api.getTransactionDetails(chain: chainId, signature: hash))
    }
  )

  /// Access to prediction-markets functionality (Agg).
  public lazy var predictionMarkets: PredictionMarkets = .init(
    api: self.api,
    dependencies: AggDependencies(
      getAddress: { [weak self] chainId in
        await self?.getAddress(chainId)
      },
      personalSign: { [weak self] chainId, params in
        guard let self else {
          throw PortalClassError.clientNotAvailable
        }
        let response = try await self.request(chainId: chainId, method: .personal_sign, params: params)
        guard let signature = response.result as? String else {
          throw PortalClassError.invalidResponseTypeForRequest
        }
        return signature
      },
      isChainConfigured: { [weak self] chainId in
        guard let self else {
          return false
        }
        return await self.getRpcUrl(forChainId: chainId) != nil
      },
      sendAsset: { [weak self] chainId, params in
        guard let self else {
          throw PortalClassError.clientNotAvailable
        }
        return try await self.sendAsset(chainId: chainId, params: params).txHash
      }
    )
  )

  /// Access to security-related functionality.
  public lazy var security: Security = .init(api: self.api)

  /// Access to delegation-related functionality.
  public lazy var delegations: DelegationsProtocol = {
    let delegations = Delegations(api: self.api.delegations)
    delegations.setSignAndSendTransaction { [weak self] transaction, chainId in
      guard let self else { throw DelegationsError.noSignerConfigured }
      return try await self.signDelegationTransaction(transaction, chainId: chainId)
    }
    return delegations
  }()

  /// Access to EVM Account Type functionality (EIP-7702 upgrade, account type status).
  public lazy var evmAccountType: EvmAccountTypeProtocol = EvmAccountType(api: self.api.evmAccountType, portal: self)

  private let apiHost: String
  private var backup: BackupOptions?
  private let binary: Mobile
  private let featureFlags: FeatureFlags?
  private var keychain: PortalKeychainProtocol
  private let maxPresignaturesPerCurve: [PresignatureSupportedCurve: Int]
  private let mpc: PortalMpcProtocol
  private let mpcHost: String
  private var presignatureManager: PresignatureManager?
  private let version: String

  /// Create a Portal instance from a Client API Key.
  ///
  /// The key is wrapped in `StaticCredentials` so the rest of the SDK is written against one
  /// credential abstraction instead of branching on "key or session" at each call site. A
  /// blank key throws `PortalCredentialError.invalidApiKey` before any other construction
  /// work (React Native / Android parity): a Portal that can never authenticate should fail
  /// here, not at its first request.
  /// - Parameters:
  ///   - apiKey: The Client API key. You can obtain this through Portal's REST API.
  ///   - withRpcConfig: (optional) A dictionary of CAIP-2 Blockchain IDs (keys) and RPC URLs (values) in `[String:String]` format.
  ///   - featureFlags: (optional) a set of flags to opt into new or experimental features
  ///   - autoApprove: (optional) Auto-approve transactions.
  ///   - apiHost: (optional) Portal's API host.
  ///   - mpcHost: (optional) Portal's MPC API host.
  /// - Throws: `PortalCredentialError.invalidApiKey` for a blank key;
  ///   `PortalArgumentError.versionNoLongerSupported` for a `version` other than `"v6"`.
  public convenience init(
    _ apiKey: String,
    withRpcConfig: [String: String] = [:],
    // Optional
    autoApprove: Bool = false,
    featureFlags: FeatureFlags? = nil,
    version: String = "v6",
    apiHost: String = "api.portalhq.io",
    mpcHost: String = "mpc.portalhq.io",
    enclaveMPCHost: String = "mpc-client.portalhq.io",
    api: PortalApiProtocol? = nil,
    binary: Mobile? = nil,
    gDrive: GDriveStorage? = nil,
    iCloud: ICloudStorage? = nil,
    keychain: PortalKeychainProtocol? = nil,
    mpc: PortalMpcProtocol? = nil,
    passwords: PasswordStorage? = nil,
    maxPresignaturesPerCurve: [PresignatureSupportedCurve: Int] = [.SECP256K1: 3]
  ) throws {
    let credentials = try PortalCredentialSupport.resolve(apiKey: apiKey, credentials: nil)
    try self.init(
      resolvedCredentials: credentials,
      withRpcConfig: withRpcConfig,
      autoApprove: autoApprove,
      featureFlags: featureFlags,
      version: version,
      apiHost: apiHost,
      mpcHost: mpcHost,
      enclaveMPCHost: enclaveMPCHost,
      api: api,
      binary: binary,
      gDrive: gDrive,
      iCloud: iCloud,
      keychain: keychain,
      mpc: mpc,
      passwords: passwords,
      maxPresignaturesPerCurve: maxPresignaturesPerCurve
    )
  }

  /// Create a Portal instance from a `PortalCredentials` source — a `PortalSession` returned
  /// by `PortalAuth`, or a host-written provider that fetches a token from the host's backend.
  ///
  /// The SDK resolves the credential again on every request, so a session that rotates or is
  /// invalidated underneath this instance takes effect immediately without rebuilding
  /// `Portal`. When the backend rejects the credential the SDK invalidates it once and runs
  /// the `onSessionInvalidated(_:)` listeners; the instance is spent afterwards, and the host
  /// should authenticate again and construct a new `Portal`. The deprecated `apiKey` bridge
  /// returns `""` for an instance built this way — a session token is never exposed there.
  /// - Parameters:
  ///   - credentials: The credential source. Shared by reference with every SDK component.
  ///   - withRpcConfig: (optional) A dictionary of CAIP-2 Blockchain IDs (keys) and RPC URLs (values) in `[String:String]` format.
  ///   - featureFlags: (optional) a set of flags to opt into new or experimental features
  ///   - autoApprove: (optional) Auto-approve transactions.
  ///   - apiHost: (optional) Portal's API host.
  ///   - mpcHost: (optional) Portal's MPC API host.
  /// - Throws: `PortalArgumentError.versionNoLongerSupported` for a `version` other than `"v6"`.
  public convenience init(
    credentials: PortalCredentials,
    withRpcConfig: [String: String] = [:],
    autoApprove: Bool = false,
    featureFlags: FeatureFlags? = nil,
    version: String = "v6",
    apiHost: String = "api.portalhq.io",
    mpcHost: String = "mpc.portalhq.io",
    enclaveMPCHost: String = "mpc-client.portalhq.io",
    api: PortalApiProtocol? = nil,
    binary: Mobile? = nil,
    gDrive: GDriveStorage? = nil,
    iCloud: ICloudStorage? = nil,
    keychain: PortalKeychainProtocol? = nil,
    mpc: PortalMpcProtocol? = nil,
    passwords: PasswordStorage? = nil,
    maxPresignaturesPerCurve: [PresignatureSupportedCurve: Int] = [.SECP256K1: 3]
  ) throws {
    try self.init(
      resolvedCredentials: credentials,
      withRpcConfig: withRpcConfig,
      autoApprove: autoApprove,
      featureFlags: featureFlags,
      version: version,
      apiHost: apiHost,
      mpcHost: mpcHost,
      enclaveMPCHost: enclaveMPCHost,
      api: api,
      binary: binary,
      gDrive: gDrive,
      iCloud: iCloud,
      keychain: keychain,
      mpc: mpc,
      passwords: passwords,
      maxPresignaturesPerCurve: maxPresignaturesPerCurve
    )
  }

  /// The one designated initializer behind both public forms. Private so a credential has
  /// always been validated (`resolveCredentials`) or handed over by the host before it is
  /// fanned out to the presignature, provider, API and MPC layers, which all share it.
  private init(
    resolvedCredentials credentials: PortalCredentials,
    withRpcConfig: [String: String],
    autoApprove: Bool,
    featureFlags: FeatureFlags?,
    version: String,
    apiHost: String,
    mpcHost: String,
    enclaveMPCHost: String,
    api: PortalApiProtocol?,
    binary: Mobile?,
    gDrive: GDriveStorage?,
    iCloud: ICloudStorage?,
    keychain: PortalKeychainProtocol?,
    mpc: PortalMpcProtocol?,
    passwords: PasswordStorage?,
    maxPresignaturesPerCurve: [PresignatureSupportedCurve: Int]
  ) throws {
    PortalLogger.shared.setLogLevel(.none)

    if version != "v6" {
      throw PortalArgumentError.versionNoLongerSupported(message: "MPC Version is not supported. Only version 'v6' is currently supported.")
    }

    self.apiHost = apiHost
    self.credentials = credentials
    self._apiKey = PortalCredentialSupport.staticApiKey(of: credentials)
    self.autoApprove = autoApprove
    // The hosts this instance was configured with count as Portal-owned for the 401 and trace
    // gates (see `PortalOwnedHosts`). Without this a custodian proxy or a private staging domain
    // would have every 401 from its own backend classified as third-party, and session
    // invalidation would silently never fire. The RPC bearer gate does not read this registry: the
    // provider is handed the same hosts directly (`configuredHosts`), so a host some *other*
    // instance registered can never receive this credential. `withRpcConfig` URLs are deliberately
    // registered nowhere: a custom RPC gateway is exactly what the bearer gate must keep untrusted.
    PortalOwnedHosts.register(apiHost, mpcHost, enclaveMPCHost)

    if let binary = binary {
      self.binary = binary
    } else if featureFlags?.useEnclaveMPCApi ?? false {
      // The enclave wrapper talks to `enclaveMPCHost` on its own transport, which no `PortalApi`
      // hooks. Without a hook of its own, a 401 there is logged as "no unauthorized hook is
      // registered" and surfaces as a missing signature while the dead session stays live — the
      // exact failure `onSessionInvalidated` exists to prevent.
      let enclaveRequests = PortalRequests()
      PortalCredentialSupport.installUnauthorizedHook(on: enclaveRequests, for: credentials, context: "EnclaveMobileWrapper")
      self.binary = EnclaveMobileWrapper(requests: enclaveRequests, enclaveMPCHost: enclaveMPCHost)
    } else {
      self.binary = MobileWrapper()
    }

    self.featureFlags = featureFlags
    self.keychain = keychain ?? PortalKeychain()
    self.maxPresignaturesPerCurve = maxPresignaturesPerCurve
    self.mpcHost = mpcHost
    self.rpcConfig = withRpcConfig.isEmpty ? Portal.buildDefaultRpcConfig(apiHost) : withRpcConfig
    self.version = version

    if featureFlags?.usePresignatures == true {
      self.presignatureManager = PresignatureManager(
        credentials: credentials,
        mpcHost: mpcHost,
        binary: self.binary,
        keychain: self.keychain,
        maxPresignaturesPerCurve: maxPresignaturesPerCurve,
        featureFlags: featureFlags
      )
    }

    self.provider = try PortalProvider(
      credentials: credentials,
      rpcConfig: self.rpcConfig,
      keychain: self.keychain,
      autoApprove: autoApprove,
      mpcHost: mpcHost,
      featureFlags: featureFlags,
      binary: self.binary,
      presignatureSource: self.presignatureManager,
      configuredHosts: [apiHost, enclaveMPCHost]
    )

    // Creating this as a variable first so it's usable to
    // fetch the client in the Task at the end of the initializer
    let api = api ?? PortalApi(credentials: credentials, apiHost: apiHost, enclaveMPCHost: enclaveMPCHost, provider: provider)
    self.api = api
    self.keychain.api = api
    self.provider.api = api

    // A host-supplied `PortalApi` may predate this Portal, so make sure its transport reports a
    // rejected credential back to `credentials` as well. This is a no-op when the transport
    // already carries a hook (`PortalApi` installs one for the credential it was built with)
    // or when it cannot report 401s at all (test doubles, custom transports).
    if let portalApi = api as? PortalApi {
      PortalCredentialSupport.installUnauthorizedHook(on: portalApi.requests, for: credentials, context: "Portal.init()")
    }

    self.mpc = mpc ?? PortalMpc(credentials: credentials, api: self.api, keychain: self.keychain, host: mpcHost, mobile: self.binary, featureFlags: featureFlags)

    // Handle iCloud storage
    let iCloudStorage: ICloudStorage
    if let iCloud = iCloud {
      iCloud.mobile = self.binary
      iCloudStorage = iCloud
    } else {
      iCloudStorage = ICloudStorage(mobile: self.binary)
    }

    // Handle GDrive storage
    let gDriveStorage: GDriveStorage
    if let gDrive = gDrive {
      gDrive.mobile = self.binary
      gDriveStorage = gDrive
    } else {
      gDriveStorage = GDriveStorage(mobile: self.binary)
    }

    // Initialize with PasskeyStorage by default
    if #available(iOS 16, *) {
      self.mpc.registerBackupMethod(
        .Passkey,
        withStorage: PasskeyStorage()
      )
    }
    self.mpc.registerBackupMethod(
      .Password,
      withStorage: passwords ?? PasswordStorage()
    )
    self.mpc.registerBackupMethod(
      .iCloud,
      withStorage: iCloudStorage
    )
    self.mpc.registerBackupMethod(
      .GoogleDrive,
      withStorage: gDriveStorage
    )
    self.mpc.registerBackupMethod(
      .local,
      withStorage: LocalFileStorage()
    )

    // Capture metrics and initialize presignature buffers.
    Task { [weak self] in
      if let client = try? await api.client {
        _ = try? await api.identify([
          "id": AnyCodable(client.id),
          "custodianId": AnyCodable(client.custodian.id)
        ])
        _ = try? await api.track(
          MetricsEvents.portalInitialized.rawValue,
          withProperties: [:]
        )
      }
      if let manager = self?.presignatureManager {
        if (try? await self?.isWalletOnDevice()) == true {
          manager.initializeBuffers()
        }
      }
    }
  }

  /// - Throws: `PortalCredentialError.invalidApiKey` for a blank or whitespace-only `apiKey`
  ///   (the legacy constructor used to accept one and then send an empty bearer on every
  ///   request); `PortalArgumentError.versionNoLongerSupported` for a `version` other than `"v6"`.
  @available(*, deprecated, renamed: "Portal", message: "We've updated our constructor to be more streamlined and support multiple wallets. Please see the migration guide at https://docs.portalhq.io/resources/migrating-from-v3-to-v4/")
  public init(
    apiKey: String,
    backup: BackupOptions,
    chainId: Int,
    keychain: PortalKeychainProtocol,
    gatewayConfig: [Int: String],
    // Optional
    isSimulator: Bool = false,
    version: String = "v6",
    autoApprove: Bool = false,
    apiHost: String = "api.portalhq.io",
    mpcHost: String = "mpc.portalhq.io",
    featureFlags: FeatureFlags? = nil
  ) throws {
    // Basic setup
    // Validate the key the same way the modern initializers do so a blank key fails here
    // instead of silently authenticating every later request with an empty bearer.
    let credentials = try PortalCredentialSupport.resolve(apiKey: apiKey, credentials: nil)
    self.binary = MobileWrapper()
    self.apiHost = apiHost
    self.credentials = credentials
    self._apiKey = PortalCredentialSupport.staticApiKey(of: credentials)
    self.autoApprove = autoApprove
    self.backup = backup
    self.gatewayConfig = gatewayConfig
    self.keychain = keychain
    self.maxPresignaturesPerCurve = [.SECP256K1: 3]
    self.mpcHost = mpcHost
    self.version = version
    self.featureFlags = featureFlags

    if version != "v6" {
      throw PortalArgumentError.versionNoLongerSupported(message: "MPC Version is not supported. Only version 'v6' is currently supported.")
    }

    //  Handle the legacy use case of using Ethereum references as keys
    let rpcConfig: [String: String] = Dictionary(gatewayConfig.map { key, value in
      let newKey = "eip155:\(key)"
      return (newKey, value)
    }, uniquingKeysWith: { first, _ in first })
    self.rpcConfig = rpcConfig

    if featureFlags?.usePresignatures == true {
      self.presignatureManager = PresignatureManager(
        credentials: credentials,
        mpcHost: mpcHost,
        binary: self.binary,
        keychain: self.keychain,
        maxPresignaturesPerCurve: self.maxPresignaturesPerCurve,
        featureFlags: featureFlags
      )
    }

    // Initialize the PortalProvider
    self.provider = try PortalProvider(
      credentials: credentials,
      rpcConfig: rpcConfig,
      keychain: keychain,
      autoApprove: autoApprove,
      mpcHost: mpcHost,
      version: version,
      featureFlags: featureFlags,
      presignatureSource: self.presignatureManager,
      // This constructor predates `enclaveMPCHost`; the enclave is never used on this path.
      configuredHosts: [apiHost]
    )

    // Retain backward compatible chainId behavior
    self.provider.chainId = chainId

    // Initialize the Portal API
    let api = PortalApi(credentials: credentials, apiHost: apiHost, provider: self.provider, featureFlags: self.featureFlags)
    self.api = api
    self.keychain.api = api

    // This is to mimic the blocking behavior of the legacy GetClient() implementation
    // It ensures address information is available at the completion of the initialization
    let semaphore = DispatchSemaphore(value: 0)
    Task {
      // Load client metadata
      try await keychain.loadMetadata()
      semaphore.signal()
    }
    semaphore.wait()
    // End legacy GetClient() implementation

    PortalLogger.shared.info("Portal initializer done!")

    // Initialize Mpc
    self.mpc = PortalMpc(
      credentials: credentials,
      api: self.api,
      keychain: keychain,
      host: mpcHost,
      isSimulator: isSimulator,
      version: version,
      mobile: self.binary,
      apiHost: self.apiHost,
      featureFlags: self.featureFlags
    )

    // Ensure storage adapters have access to the Portal API
    if let gDrive = backup.gdrive {
      gDrive.mobile = self.binary
      self.mpc.registerBackupMethod(.GoogleDrive, withStorage: gDrive)
    }
    if let iCloud = backup.icloud {
      iCloud.mobile = self.binary
      self.mpc.registerBackupMethod(.iCloud, withStorage: iCloud)
    }
    if let local = backup.local {
      self.mpc.registerBackupMethod(.local, withStorage: local)
    }
    if let passwords = backup.passwordStorage {
      self.mpc.registerBackupMethod(.Password, withStorage: passwords)
    }
    if #available(iOS 16, *) {
      if let passkeys = backup.passkeyStorage {
        passkeys.credentials = credentials
        mpc.registerBackupMethod(.Passkey, withStorage: passkeys)
      }
    }

    // Capture analytics and initialize presignature buffers.
    Task { [weak self] in
      if let client = try? await api.client {
        _ = try? await api.identify(["id": AnyCodable(client.id), "custodianId": AnyCodable(client.custodian.id)])
        _ = try? await api.track(MetricsEvents.portalInitialized.rawValue, withProperties: [:])
      }
      if let manager = self?.presignatureManager {
        if (try? await self?.isWalletOnDevice()) == true {
          manager.initializeBuffers()
        }
      }
    }
  }

  /**********************************
   * Public functions
   **********************************/

  /// Changes the SDK log verbosity at runtime without reinitializing Portal.
  ///
  /// Each level includes everything above it:
  /// - `.none`  — **default**, no logs emitted.
  /// - `.error` — only things that broke (failed transactions, network failures, binary crashes).
  /// - `.warn`  — something is off but not broken (deprecated method usage, retry attempts, slow responses).
  /// - `.info`  — normal operational milestones (signing started, share generated, connection established).
  /// - `.debug` — everything, including internals (request/response payloads, timing, state transitions).
  ///
  /// The change takes effect immediately for all SDK components.
  ///
  /// - Parameter level: The desired log level.
  public func setLogLevel(_ level: PortalLogLevel) {
    PortalLogger.shared.setLogLevel(level)
  }

  /// Ends the session this `Portal` was constructed with.
  ///
  /// Invalidates the underlying `PortalCredentials` — for a `PortalSession` that clears the
  /// in-memory token and deletes the persisted copy — so no later request can present it.
  /// This is the host-initiated sign-out and it is silent: `onSessionInvalidated(_:)`
  /// listeners fire only when the backend rejects the credential, never when the host clears
  /// it. A `Portal` built from a Client API Key has nothing to clear, so this is a no-op
  /// there. The instance is spent afterwards; authenticate again and construct a new `Portal`.
  ///
  /// `async` for parity with Android's `suspend fun clearSession()`, and so a future session
  /// type can perform asynchronous cleanup without a signature change.
  /// - Throws: Whatever the credential's `invalidate()` throws when its persisted copy could
  ///   not be deleted. The in-memory session is over either way, and the call is retryable: for
  ///   a `PortalSession` the next `clearSession()` runs the delete again rather than returning
  ///   success while a restorable copy is still on disk.
  public func clearSession() async throws {
    try PortalCredentialSupport.invalidate(self.credentials)
  }

  /// Registers `listener` to run once, on the main actor, after the backend rejects this
  /// `Portal`'s credential (an HTTP 401 or an MPC `AUTH_FAILED`) and the SDK has invalidated it.
  ///
  /// This is the host's cue to route to sign-in. It never fires for a host-initiated
  /// `clearSession()`, and never for a `Portal` built from a Client API Key, whose key is not a
  /// session (that subscription hands back `PortalSessionInvalidationHandle.spent`). A
  /// credential that was already rejected by the time the host subscribes — `init` starts an
  /// authenticated client fetch immediately, and its 401 can land first — has that rejection
  /// replayed: the listener runs once, on the main actor, as if it had been subscribed in time.
  /// Do not subscribe again on the same `Portal` from inside the listener: the instance is spent,
  /// and a new subscription would be replayed to as well.
  /// - Parameter listener: Called at most once, on the main actor.
  /// - Returns: A handle whose `cancel()` removes the listener and suppresses a delivery the SDK
  ///   has already queued to the main actor but not yet run, so a host that replaces its `Portal`
  ///   and subscribes on the new one in the same turn never hears the old instance's rejection.
  ///   It is not cancelled on deallocation (React Native / Android parity), so it only needs to
  ///   be kept by hosts that intend to unsubscribe. The listener itself is retained until it
  ///   fires or the credential is deallocated, so capture `self` weakly inside it — a view
  ///   controller captured strongly would live exactly as long as the session does.
  @discardableResult
  public func onSessionInvalidated(_ listener: @escaping @MainActor () -> Void) -> PortalSessionInvalidationHandle {
    PortalCredentialSupport.onInvalidated(self.credentials, listener: listener)
  }

  // Primitive helpers

  /// Registers a storage implementation for a specific backup method.
  ///
  /// This method allows you to provide custom storage implementations for different
  /// backup methods. Use this to customize how backup data is stored and retrieved.
  ///
  /// - Parameters:
  ///   - method: The backup method to register. Supported methods include:
  ///     - `.GoogleDrive`: Google Drive storage
  ///     - `.iCloud`: iCloud storage
  ///     - `.Password`: Password-protected storage
  ///     - `.Passkey`: Passkey authentication storage
  ///     - `.Firebase`: Firebase authentication storage
  ///     - `.local`: Local storage
  ///     - `.Unknown`: Can be used for custom storage
  ///   - withStorage: A custom implementation of `PortalStorage` protocol that handles
  ///     the storage operations for the specified backup method.
  ///
  /// - Note: Each backup method must have a registered storage implementation
  ///   before it can be used for backup or recovery operations.
  public func registerBackupMethod(_ method: BackupMethods, withStorage: PortalStorage) {
    self.mpc.registerBackupMethod(method, withStorage: withStorage)
  }

  /// Configures Google Drive settings for the SDK.
  ///
  /// This method allows you to configure where backups are stored in Google Drive:
  /// - **App Data Folder**: A hidden, app-specific storage area that is not visible to the user in their Google Drive interface. This is ideal for sensitive data or configurations that the user doesn't need to manage directly.
  /// - **Google Drive Files**: A visible folder in the user's Google Drive, accessible and manageable by the user. This is suitable for backups the user might want to view, share, or organize manually.
  ///
  /// - Parameters:
  ///   - clientId: The client ID for the Google Drive integration.
  ///   - folderName: The name of the folder to be used for storing data in Google Drive. Defaults to `"_PORTAL_MPC_DO_NOT_DELETE_"`.
  ///
  /// - Throws: An error if the Google Drive configuration fails.
  ///
  /// Use this method to set up Google Drive integration for backing and recover.
  @available(*, deprecated, message: "Use setGDriveConfiguration(clientId:backupOption:) instead.")
  public func setGDriveConfiguration(
    clientId: String,
    folderName: String = "_PORTAL_MPC_DO_NOT_DELETE_"
  ) throws {
    try self.mpc.setGDriveConfiguration(clientId: clientId, backupOption: .gdriveFolder(folderName: folderName))
  }

  /// Configures Google Drive settings for the SDK with a specified backup option.
  ///
  /// This method allows you to set up Google Drive integration and choose the backup storage strategy using the `GDriveBackupOption` enum.
  ///
  /// - Parameters:
  ///   - clientId: The client ID for the Google Drive integration.
  ///   - backupOption: An option from the `GDriveBackupOption` enum that specifies the backup/recover storage type:
  ///     - `appDataFolder`: Stores backups in the hidden, app-specific "App Data Folder" in Google Drive. This folder is not visible to the user.
  ///     - `appDataFolderWithFallback`: Attempts to store backups and recover using the "App Data Folder". If recover fails, it automatically falls back to a user-visible Google Drive.
  ///     - `gdriveFolder(folderName: String)`: Stores backups in a user-visible folder in Google Drive with the specified `folderName`.
  ///
  /// - Throws: An error if the Google Drive configuration fails.
  ///
  /// ## Important Notes:
  /// - The `appDataFolder` and `appDataFolderWithFallback` options are supported starting from SDK version 4.2.0. Those options cannot be used with an earlier SDK version, backups stored in the App Data Folder will be lost.
  /// - Choose the appropriate backup option based on your application's requirements. For example, use the `App Data Folder` for sensitive or hidden backups, and a visible folder for backups the user may want to manage manually.
  public func setGDriveConfiguration(clientId: String, backupOption: GDriveBackupOption) throws {
    try self.mpc.setGDriveConfiguration(clientId: clientId, backupOption: backupOption)
  }

  /// Sets the view controller to be used for presenting Google Drive-related UI.
  ///
  /// - Parameter view: A `UIViewController` instance that will be used to present Google Drive UI components.
  ///
  /// - Throws: An error if the Google Drive view configuration fails.
  ///
  /// Use this method to specify the view controller that handles Google Drive-related interactions or presentations.
  public func setGDriveView(_ view: UIViewController) throws {
    try self.mpc.setGDriveView(view)
  }

  /// Clears the stored Google Drive session so the next backup or recovery runs
  /// a fresh interactive Google sign-in.
  ///
  /// Use this to recover from a revoked or expired Google grant, or to let the
  /// user switch Google accounts. Requires `setGDriveConfiguration` to have been
  /// called; no presenting view is needed.
  ///
  /// - Throws: `MpcError.backupMethodNotRegistered` if Google Drive backup is not
  ///   registered, or `GDriveClientError.authenticationNotInitialized` if it has
  ///   not been configured.
  public func gDriveSignOut() throws {
    try self.mpc.gDriveSignOut()
  }

  /// Sets the presentation anchor for passkey authentication dialogs.
  ///
  /// This method configures where passkey authentication UI components will be presented
  /// in your application's interface.
  ///
  /// - Parameter anchor: The window anchor where passkey authentication UI will be presented.
  ///
  /// - Throws: Errors if the passkey anchor configuration fails.
  ///
  /// - Note: Required to be called before using passkey backup or recovery methods.
  @available(iOS 16, *)
  public func setPasskeyAuthenticationAnchor(_ anchor: ASPresentationAnchor) throws {
    try self.mpc.setPasskeyAuthenticationAnchor(anchor)
  }

  /// Configures the passkey authentication settings.
  ///
  /// This method sets up the required configuration for using passkeys as a backup
  /// and authentication method.
  ///
  /// - Parameters:
  ///   - relyingParty: The relying party identifier for WebAuthn/passkey authentication.
  ///     This is typically your application's domain name.
  ///   - webAuthnHost: The WebAuthn host that will handle passkey operations.
  ///     This should match your application's authentication server.
  ///
  /// - Throws: Errors if the passkey configuration fails.
  ///
  /// - Note: Must be called before using passkey backup or recovery methods.
  ///   The relying party should match your application's domain name for security purposes.
  @available(iOS 16, *)
  public func setPasskeyConfiguration(relyingParty: String, webAuthnHost: String = "backup.web.portalhq.io") throws {
    try self.mpc.setPasskeyConfiguration(relyingParty: relyingParty, webAuthnHost: webAuthnHost)
  }

  /// Sets the password used for the Password backup method.
  ///
  /// This method configures the password that will be used to encrypt and decrypt
  /// wallet backups when using the `.Password` backup method.
  ///
  /// - Parameter value: The password string to use for backup encryption/decryption.
  ///
  /// - Throws: `MpcError.backupMethodNotRegistered` if the Password backup method
  ///   has not been registered using `registerBackupMethod`.
  ///
  /// - Note: Must be called before using the `.Password` backup method for
  ///   wallet backup or recovery operations.
  public func setPassword(_ value: String) throws {
    try self.mpc.setPassword(value)
  }

  // Wallet management helpers

  /// Creates a backup of the wallet using the specified backup method.
  ///
  /// This method initiates the wallet backup process, which involves encrypting the wallet data
  /// and preparing it for storage. The progress of the backup can be monitored through the optional callback.
  ///
  /// - Parameters:
  ///   - method: The backup method to use. Supported methods include:
  ///     - `.GoogleDrive`: Back up to Google Drive
  ///     - `.iCloud`: Back up to iCloud
  ///     - `.Password`: Back up with password protection
  ///     - `.Passkey`: Back up with passkey authentication
  ///     - `.local`: Back up to local storage
  ///   - usingProgressCallback: Optional callback to track the backup progress.
  ///     The callback receives an `MpcStatus` object containing:
  ///     - `status`: The current operation being performed:
  ///       - `.readingShare`: Reading the share data
  ///       - `.generatingShare`: Creating the backup share
  ///       - `.parsingShare`: Processing the share data
  ///       - `.encryptingShare`: Encrypting the share data
  ///       - `.storingShare`: Saving the encrypted share
  ///       - `.done`: Process completed
  ///     - `done`: Boolean indicating whether the whole operation is complete
  ///
  /// - Returns: A tuple containing:
  ///   - `cipherText`: The encrypted backup data
  ///   - `storageCallback`: A callback function that must be called to complete the backup process
  ///     and update the server state
  ///
  /// - Throws: Various backup method-specific errors if the backup process fails
  ///
  /// - Note: With Portal-Managed Backups, the backup is complete when this returns. With
  ///   Self-Managed Backups, it is not complete until the storageCallback succeeds: the callback
  ///   marks exactly this backup's share pairs as stored, confirms Portal lists them as the
  ///   active backup, and refreshes local metadata. Until a backup completes, Portal keeps the
  ///   previous backup active. If the callback throws:
  ///   - A 404 (`PortalRequestsError.clientError`): a newer backup replaced this one, so its
  ///     cipher text can never become active. Keep the previous cipher text as the current one,
  ///     and run the backup again.
  ///   - `MpcError.backupCompletionNotConfirmed`: Portal accepted the completion but lists
  ///     another backup as active. Keep both cipher texts, since recovery uses the one stored
  ///     for the active backup, and run the backup again.
  ///   - Any other error: the backup may still have completed. Keep both cipher texts and call
  ///     the callback again, which is safe to repeat.
  ///   If Portal accepts the completion but can't be read back, the callback resolves without
  ///   confirming it; the next backup that completes resolves that.
  ///   To store the cipher text yourself, prefer `backupWalletWithResult`, which also returns
  ///   the backup share pair ids.
  public func backupWallet(
    _ method: BackupMethods,
    usingProgressCallback: ((MpcStatus) -> Void)? = nil
  ) async throws -> (cipherText: String, storageCallback: () async throws -> Void) {
    let result = try await backupWalletWithResult(method, usingProgressCallback: usingProgressCallback)

    return (
      cipherText: result.cipherText,
      storageCallback: result.storageCallback
    )
  }

  /// Backs up the wallet like `backupWallet`, and also returns the backup share pairs the backup
  /// created, for apps that store the cipher text themselves.
  ///
  /// Portal keeps the previous backup as the active one until this backup completes, so an
  /// interrupted backup leaves the previous one recoverable:
  /// - **Portal-Managed Backups:** Portal stores the cipher text, and the backup is already
  ///   complete when this returns. `storageCallback` only confirms it again.
  /// - **Self-Managed Backups:** store `cipherText` under every id in `backupSharePairIds`, next to
  ///   the previous backup's cipher text, then call `storageCallback`. Recovery uses the cipher
  ///   text stored for the active pair (see `recoverWallet`). If you also keep one cipher text per
  ///   backup method, make this one current only once `api.getClient()` lists every id in
  ///   `backupSharePairIds` as a completed pair for the method, since `storageCallback` also
  ///   resolves when Portal can't be read back. `storageCallback` marks exactly these pairs as
  ///   stored and confirms Portal lists them as the active backup. If the callback throws:
  ///     - A 404 (`PortalRequestsError.clientError`): a newer backup replaced this one, so its
  ///       cipher text can never become active. Keep the previous cipher text as the current
  ///       one, and run the backup again.
  ///     - `MpcError.backupCompletionNotConfirmed`: Portal accepted the completion but lists
  ///       another backup as active. Keep both cipher texts, since recovery uses the one stored
  ///       for the active backup, and run the backup again.
  ///     - Any other error: the backup may still have completed. Keep both cipher texts and
  ///       call the callback again, which is safe to repeat.
  ///
  /// - Parameters:
  ///   - method: The backup method to use.
  ///   - usingProgressCallback: Optional callback to track the backup progress.
  /// - Returns: The cipher text, the backup share pair ids (one per curve) and the storage callback.
  public func backupWalletWithResult(
    _ method: BackupMethods,
    usingProgressCallback: ((MpcStatus) -> Void)? = nil
  ) async throws -> PortalBackupWalletResult {
    let response = try await mpc.backup(method, usingProgressCallback: usingProgressCallback)

    return PortalBackupWalletResult(
      cipherText: response.cipherText,
      backupSharePairIds: response.shareIds,
      storageCallback: storageCallback(for: response)
    )
  }

  /// The callback that completes a backup: the MPC layer's own when it built one, otherwise one
  /// that marks the response's share pairs as stored, as earlier versions did.
  private func storageCallback(for response: PortalMpcBackupResponse) -> () async throws -> Void {
    if let completeBackup = response.completeBackup {
      // `PortalMpc` holds the API and the keychain weakly. The callback keeps this `Portal`, and
      // with it both, alive until it runs, as the callback of earlier versions did.
      return { [self] in
        defer { withExtendedLifetime(self) {} }
        try await completeBackup()
      }
    }

    // Reuse the backup operation's trace ID for correlation.
    return {
      try await self.api.updateShareStatus(
        .backup,
        status: .STORED_CLIENT_BACKUP_SHARE,
        sharePairIds: response.shareIds,
        traceId: response.traceId
      )
      try await self.api.refreshClient(traceId: response.traceId)
      try await self.keychain.loadMetadata()
    }
  }

  /// Creates a new wallet and generates addresses for supported chains.
  ///
  /// This method initiates the wallet creation process, which involves multiple steps such as
  /// generating shares, encrypting them, and storing them securely. The progress of these steps
  /// can be monitored through the optional callback.
  ///
  /// - Parameter usingProgressCallback: Optional callback to track the wallet creation progress.
  ///   The callback receives an `MpcStatus` object containing:
  ///   - `status`: The current operation being performed:
  ///     - `.generatingShare`: Creating the initial share
  ///     - `.parsingShare`: Processing the share data
  ///     - `.storingShare`: Saving the encrypted share
  ///     - `.done`: Process completed
  ///   - `done`: Boolean indicating whether the current operation is complete
  ///
  /// - Returns: A `PortalCreateWalletResponse` containing the generated Ethereum and Solana addresses.
  ///
  /// - Throws: `PortalClassError.cannotCreateWallet` if wallet creation fails.
  ///
  /// - Note: The callback is invoked multiple times during the wallet creation process,
  ///   allowing you to update your UI with the current progress.
  public func createWallet(usingProgressCallback: ((MpcStatus) -> Void)? = nil) async throws -> PortalCreateWalletResponse {
    let addresses = try await mpc.generate(withProgressCallback: usingProgressCallback)

    guard let ethereumAddress = addresses[.eip155] ?? nil,
          let solanaAddress = addresses[.solana] ?? nil
    else {
      throw PortalClassError.cannotCreateWallet
    }

    self.presignatureManager?.initializeBuffers()

    return PortalCreateWalletResponse(
      ethereum: ethereumAddress,
      solana: solanaAddress
    )
  }

  /// Creates a dedicated Solana wallet during v3 to v4 migration.
  ///
  /// This method is specifically designed for use during SDK version migration and should not be used
  /// in new implementations. For new wallet creation, use `createWallet()` instead.
  ///
  /// - Parameter usingProgressCallback: Optional callback to track the wallet creation progress.
  ///   The callback receives an `MpcStatus` object containing:
  ///   - `status`: The current operation being performed:
  ///     - `.generatingShare`: Creating the initial share
  ///     - `.parsingShare`: Processing the share data
  ///     - `.storingShare`: Saving the encrypted share
  ///     - `.done`: Process completed
  ///   - `done`: Boolean indicating whether the current operation is complete
  ///
  /// - Returns: The generated Solana wallet address as a string.
  ///
  /// - Throws: Various MPC-related errors if wallet generation fails.
  ///
  /// - Important: This function is only for v3 to v4 migration purposes.
  ///   New implementations should use `createWallet()` instead.
  public func createSolanaWallet(usingProgressCallback: ((MpcStatus) -> Void)? = nil) async throws -> String {
    let addresses = try await mpc.generateSolanaWallet(usingProgressCallback: usingProgressCallback)
    return addresses
  }

  /// Extracts the private key from the wallet using a specified backup method.
  ///
  /// This function allows you to retrieve the raw private key from a wallet after proving ownership
  /// through one of the supported backup methods. The private key can then be used to import the wallet
  /// into other applications or wallets.
  ///
  /// - Parameters:
  ///   - method: The backup method to use for authentication. Supported methods include:
  ///     - `.GoogleDrive`: Authenticate using Google Drive backup
  ///     - `.iCloud`: Authenticate using iCloud backup
  ///     - `.Password`: Authenticate using password
  ///     - `.Passkey`: Authenticate using passkey
  ///     - `.local`: Authenticate using local backup
  ///   - withCipherText: Optional cipher text from a previous backup. Required for some backup methods.
  ///   - andOrganizationBackupShare: Optional backup share provided by the organization.
  ///
  /// - Returns: The Ethereum private key as a hexadecimal string.
  ///
  /// - Throws:
  ///   - `MpcError.unableToEjectWallet` if no Ethereum private key is found
  ///   - Various backup method-specific errors if authentication fails
  ///
  /// - Warning: Providing the custodian backup share to the client device puts both MPC shares on a single device,
  ///   removing the multi-party security benefits of MPC. This operation should only be done for users who want
  ///   to move off of MPC and into a single private key. Use `portal.eject()` at your own risk!
  ///
  /// - Note: This method only returns the Ethereum private key. For multi-chain support,
  ///   use `ejectPrivateKeys()` instead.
  ///
  /// - Note: With Self-Managed Backups, pass the cipher text and the organization backup share of
  ///   the same backup: the one Portal lists as active, whose SECP256K1 backup share pair you can
  ///   read from `portal.api.getClient()`. After an interrupted re-backup, the newest
  ///   organization share can belong to the backup that never completed.
  public func eject(
    _ method: BackupMethods,
    withCipherText: String? = nil,
    andOrganizationBackupShare: String? = nil
  ) async throws -> String {
    let privateKeys = try await mpc.eject(
      method,
      withCipherText: withCipherText,
      andOrganizationBackupShare: andOrganizationBackupShare,
      andOrganizationSolanaBackupShare: nil
    )

    guard let privateKey = privateKeys[.eip155] else {
      throw MpcError.unableToEjectWallet("No Ethereum private key found.")
    }

    return privateKey
  }

  /// Extracts all private keys from the wallet using a specified backup method.
  ///
  /// This function allows you to retrieve the raw private keys for all supported chains after proving ownership
  /// through one of the supported backup methods. The private keys can then be used to import the wallet
  /// into other applications or wallets.
  ///
  /// - Parameters:
  ///   - method: The backup method to use for authentication. Supported methods include:
  ///     - `.GoogleDrive`: Authenticate using Google Drive backup
  ///     - `.iCloud`: Authenticate using iCloud backup
  ///     - `.Password`: Authenticate using password
  ///     - `.Passkey`: Authenticate using passkey
  ///     - `.local`: Authenticate using local backup
  ///   - withCipherText: Optional cipher text from a previous backup.
  ///   - andOrganizationBackupShare: Optional backup share provided by the organization for EVM chains.
  ///   - andOrganizationSolanaBackupShare: Optional backup share provided by the organization specifically for Solana.
  ///
  /// - Returns: A dictionary mapping `PortalNamespace` to private keys, where:
  ///   - `.eip155` key contains the Ethereum/EVM private key
  ///   - `.solana` key contains the Solana private key
  ///
  /// - Throws: Various backup method-specific errors if authentication fails.
  ///
  /// - Warning: Providing the custodian backup share to the client device puts both MPC shares on a single device,
  ///   removing the multi-party security benefits of MPC. This operation should only be done for users who want
  ///   to move off of MPC and into a single private key. Use `portal.ejectPrivateKeys()` at your own risk!
  ///
  /// - Note: This is the multi-chain version of `eject()`. Use this method when you need to
  ///   retrieve private keys for multiple chains simultaneously.
  ///
  /// - Note: With Self-Managed Backups, pass the cipher text and the organization backup shares of
  ///   the same backup: the one Portal lists as active, whose backup share pair per wallet you can
  ///   read from `portal.api.getClient()`. After an interrupted re-backup, the newest
  ///   organization shares can belong to the backup that never completed.
  public func ejectPrivateKeys(
    _ method: BackupMethods,
    withCipherText: String? = nil,
    andOrganizationBackupShare: String? = nil,
    andOrganizationSolanaBackupShare: String? = nil
  ) async throws -> [PortalNamespace: String] {
    let privateKeys = try await mpc.eject(
      method,
      withCipherText: withCipherText,
      andOrganizationBackupShare: andOrganizationBackupShare,
      andOrganizationSolanaBackupShare: andOrganizationSolanaBackupShare
    )

    return privateKeys
  }

  /// Recovers a wallet using a specified backup method.
  ///
  /// This method initiates the wallet recovery process, which involves retrieving and reconstructing the wallet
  /// from a previous backup. The progress of the recovery steps can be monitored through the optional callback.
  ///
  /// - Parameters:
  ///   - method: The backup method to use for recovery. Supported methods include:
  ///     - `.GoogleDrive`: Recover from Google Drive backup
  ///     - `.iCloud`: Recover from iCloud backup
  ///     - `.Password`: Recover using password
  ///     - `.Passkey`: Recover using passkey
  ///     - `.local`: Recover from local backup
  ///   - withCipherText: Optional cipher text from a previous backup. Required for some backup methods.
  ///   - usingProgressCallback: Optional callback to track the recovery progress.
  ///     The callback receives an `MpcStatus` object containing:
  ///     - `status`: The current operation being performed:
  ///       - `.readingShare`: Reading the stored share
  ///       - `.decryptingShare`: Decrypting the share
  ///       - `.parsingShare`: Parsing the share data
  ///       - `.generatingShare`: Generating the share data
  ///       - `.storingShare`: Saving the recovered share
  ///       - `.done`: Process completed
  ///     - `done`: Boolean indicating whether the whole operation is complete
  ///
  /// - Returns: A `PortalRecoverWalletResponse` containing:
  ///   - `ethereum`: The recovered Ethereum address
  ///   - `solana`: The recovered Solana address, if available
  ///
  /// - Throws:
  ///   - `PortalClassError.cannotRecoverWallet` if the Ethereum address cannot be recovered
  ///   - Various backup method-specific errors if recovery fails
  ///
  /// - Note: The callback is invoked multiple times during the recovery process,
  ///   allowing you to update your UI with the current progress.
  ///
  /// - Note: Recovery uses the backup Portal lists as active for the method. With Self-Managed
  ///   Backups, pass the cipher text of that backup: store each cipher text under every id in the
  ///   `backupSharePairIds` `backupWalletWithResult` returned, then read the client
  ///   (`portal.api.getClient()`) and use the cipher text stored for the SECP256K1 wallet's
  ///   completed backup share pair for the method. A cipher text of a backup that never
  ///   completed fails with `MpcError.backupSharePairNotActive` for Google Drive and with a
  ///   decryption error for iCloud, local storage, Passkey, and Firebase. Password backups are
  ///   not checked by the SDK, so Portal rejects one that never completed during recovery.
  ///   Cipher texts stored before they were keyed by pair need a fallback, such as the one
  ///   stored for the method.
  public func recoverWallet(
    _ method: BackupMethods,
    withCipherText: String? = nil,
    usingProgressCallback: ((MpcStatus) -> Void)? = nil
  ) async throws -> PortalRecoverWalletResponse {
    let addresses = try await mpc.recover(method, withCipherText: withCipherText, usingProgressCallback: usingProgressCallback)

    guard let ethereumAddress = addresses[.eip155] ?? nil
    else {
      throw PortalClassError.cannotRecoverWallet
    }

    await self.presignatureManager?.deleteAll()
    self.presignatureManager?.initializeBuffers()

    return PortalRecoverWalletResponse(
      ethereum: ethereumAddress,
      solana: addresses[.solana] ?? nil
    )
  }

  /// Generates a Solana wallet and creates backup shares during v3 to v4 migration.
  ///
  /// This method is specifically designed for use during SDK version migration and should not be used
  /// in new implementations. For new wallet creation, use `createWallet()` instead.
  ///
  /// - Parameters:
  ///   - method: The backup method to use for storing the backup shares. Supported methods include:
  ///     - `.GoogleDrive`: Store in Google Drive
  ///     - `.iCloud`: Store in iCloud
  ///     - `.Password`: Protect with password
  ///     - `.Passkey`: Protect with passkey
  ///     - `.local`: Store locally
  ///   - usingProgressCallback: Optional callback to track the wallet creation progress.
  ///     The callback receives an `MpcStatus` object containing:
  ///     - `status`: The current operation being performed:
  ///       - `.generatingShare`: Creating the initial share
  ///       - `.parsingShare`: Processing the share data
  ///       - `.storingShare`: Saving the encrypted share
  ///       - `.readingShare`: Reading the stored share
  ///       - `.encryptingShare`: Encrypting the generated share
  ///       - `.decryptingShare`: Decrypting the share
  ///       - `.done`: Process completed
  ///     - `done`: Boolean indicating whether the whole operation is complete
  ///
  /// - Returns: A tuple containing:
  ///   - `solanaAddress`: The generated Solana wallet address
  ///   - `cipherText`: The encrypted backup data
  ///   - `storageCallback`: A callback function that must be called to complete the backup process
  ///
  /// - Throws: Various MPC-related errors if wallet generation or backup creation fails
  ///
  /// - Important: This function is only for v3 to v4 migration purposes.
  ///   New implementations should use `createWallet()` instead.
  ///
  /// - Note: With Self-Managed Backups, the backup process is not complete until the storageCallback
  ///   succeeds. With Portal-Managed Backups, it is complete when this returns.
  public func generateSolanaWalletAndBackupShares(
    _ method: BackupMethods, usingProgressCallback: ((MpcStatus) -> Void)? = nil
  ) async throws -> (solanaAddress: String, cipherText: String, storageCallback: () async throws -> Void) {
    // Run generateSolanaWalletAndBackupShares
    let result = try await mpc.generateSolanaWalletAndBackupShares(backupMethod: method, usingProgressCallback: usingProgressCallback)

    return (
      solanaAddress: result.solanaAddress,
      cipherText: result.backupResponse.cipherText,
      storageCallback: storageCallback(for: result.backupResponse)
    )
  }

  // Keychain helpers

  /// Deletes all wallet shares from the device's keychain.
  ///
  /// This method removes all stored wallet shares from the device, effectively
  /// removing access to the wallet from this device. The wallet can be restored
  /// later using backup methods if they were previously configured.
  ///
  /// - Throws: Keychain-related errors if the deletion fails.
  ///
  /// - Warning: After calling this method, you will not be able to sign transactions
  ///   or access the wallet from this device until it is recovered using a backup method.
  public func deleteShares() async throws {
    try await self.keychain.deleteShares()
    await self.presignatureManager?.deleteAll()
  }

  /// Retrieves the wallet address for a specific blockchain.
  ///
  /// This method attempts to fetch the wallet address associated with the specified
  /// chain ID from the device's keychain.
  ///
  /// - Parameter forChainId: The chain identifier
  ///
  /// - Returns: The wallet address as a string if found, nil otherwise.
  ///
  ///   For Bitcoin, pass one of the P2WPKH chain IDs the SDK signs with:
  ///   `bip122:000000000019d6689c085ae165831e93-p2wpkh` returns the mainnet P2WPKH address and
  ///   `bip122:000000000933ea01ad0ee984209779ba-p2wpkh` the testnet one. Any other `bip122:` chain
  ///   ID returns nil, because it does not say which Bitcoin address it means.
  ///
  /// - Note: This method handles errors internally and returns nil instead of throwing.
  ///   For error handling, use `getAddresses()` instead.
  public func getAddress(_ forChainId: String) async -> String? {
    do {
      let address = try await keychain.getAddress(forChainId)

      return address
    } catch {
      return nil
    }
  }

  /// Retrieves all wallet addresses for supported blockchains.
  ///
  /// This method fetches all wallet addresses stored in the device's keychain across
  /// all supported blockchain namespaces.
  ///
  /// - Returns: A dictionary mapping `PortalNamespace` to wallet addresses, where:
  ///   - `.eip155` holds the Ethereum/EVM address
  ///   - `.solana` holds the Solana address
  ///   - `.stellar` holds the Stellar address
  ///   - `.tron` holds the Tron address
  ///   - `.xrpl` holds the XRP Ledger classic address
  ///
  ///   An entry is present only for a namespace the Portal API returned an address for. `.eip155`,
  ///   `.tron` and `.xrpl` are present when the client has a SECP256K1 wallet, `.solana` and
  ///   `.stellar` when it has an ED25519 wallet. A namespace is absent from the dictionary when the
  ///   client has no wallet for it or the Portal API returned a blank address for it, so it is
  ///   missing from `keys` and `count` and reads as `nil` by subscript.
  ///
  ///   `.bip122` is never present. Bitcoin has no single canonical address, so the Portal API leaves
  ///   `bip122.address` blank and returns a P2WPKH address per network instead. Read those with
  ///   `getAddress(_:)` and a P2WPKH chain ID.
  ///
  /// - Throws: Keychain-related errors if the retrieval fails.
  ///
  /// - Note: Unlike `getAddress(_:)`, this method throws errors instead of returning nil
  ///   when access to the keychain fails.
  public func getAddresses() async throws -> [PortalNamespace: String?] {
    try await self.keychain.getAddresses()
  }

  // MARK: - Provider helpers

  /// Emits an event with associated data through the provider.
  ///
  /// This method allows you to emit custom events that can be listened to
  /// using the `on()` and `once()` methods.
  ///
  /// - Parameters:
  ///   - event: The event type to emit. Supported events include:
  ///     - `.ChainChanged`: Emitted when the active blockchain changes
  ///     - `.PortalConnectChainChanged`: Emitted when Portal Connect chain changes
  ///     - `.Connect`: Emitted on successful connection
  ///     - `.ConnectError`: Emitted when a connection error occurs
  ///     - `.Disconnect`: Emitted on disconnection
  ///     - `.PortalSignatureReceived`: Emitted when a signature is received
  ///     - `.PortalSigningApproved`: Emitted when signing is approved
  ///     - `.PortalSigningRejected`: Emitted when signing is rejected
  ///     - `.PortalConnectSigningRequested`: Emitted when Portal Connect requests signing
  ///     - `.PortalSigningRequested`: Emitted when signing is requested
  ///     - `.PortalGetSessionRequest`: Emitted for session requests
  ///     - `.PortalDappSessionRequested`: Emitted when a dApp requests a session
  ///     - `.PortalDappSessionApproved`: Emitted when a dApp session is approved
  ///     - `.PortalDappSessionRejected`: Emitted when a dApp session is rejected
  ///   - data: Any data to be passed along with the event.
  ///
  /// - Note: The emitted event can be captured by any listeners registered
  ///   for that specific event type.
  public func emit(_ event: Events, data: Any) {
    _ = self.provider.emit(event: event.rawValue, data: data)
  }

  /// Registers a callback to handle events emitted by the provider.
  ///
  /// This method sets up a persistent listener for a specific event type. The callback
  /// will be called every time the specified event is emitted.
  ///
  /// - Parameters:
  ///   - event: The event type to listen for. Supported events include:
  ///     - `.ChainChanged`: Triggered when the active blockchain changes
  ///     - `.PortalConnectChainChanged`: Triggered when Portal Connect chain changes
  ///     - `.Connect`: Triggered on successful connection
  ///     - `.ConnectError`: Triggered when a connection error occurs
  ///     - `.Disconnect`: Triggered on disconnection
  ///     - `.PortalSignatureReceived`: Triggered when a signature is received
  ///     - `.PortalSigningApproved`: Triggered when signing is approved
  ///     - `.PortalSigningRejected`: Triggered when signing is rejected
  ///     - `.PortalConnectSigningRequested`: Triggered when Portal Connect requests signing
  ///     - `.PortalSigningRequested`: Triggered when signing is requested
  ///     - `.PortalGetSessionRequest`: Triggered for session requests
  ///     - `.PortalDappSessionRequested`: Triggered when a dApp requests a session
  ///     - `.PortalDappSessionApproved`: Triggered when a dApp session is approved
  ///     - `.PortalDappSessionRejected`: Triggered when a dApp session is rejected
  ///   - callback: The function to be called when the event occurs. The callback receives
  ///     the event data as its parameter.
  ///
  /// - Note: The callback will continue to be called for all future events until explicitly
  ///   removed. For one-time event handling, use `once()` instead.
  public func on(event: Events, callback: @escaping (Any) -> Void) {
    _ = self.provider.on(event: event.rawValue, callback: callback)
  }

  /// Registers a one-time callback to handle a single occurrence of an event.
  ///
  /// This method sets up a listener that will be triggered only once for the specified event type.
  /// After the event occurs and the callback is executed, the listener is automatically removed.
  ///
  /// - Parameters:
  ///   - event: The event type to listen for. Supported events include:
  ///     - `.ChainChanged`: Triggered when the active blockchain changes
  ///     - `.PortalConnectChainChanged`: Triggered when Portal Connect chain changes
  ///     - `.Connect`: Triggered on successful connection
  ///     - `.ConnectError`: Triggered when a connection error occurs
  ///     - `.Disconnect`: Triggered on disconnection
  ///     - `.PortalSignatureReceived`: Triggered when a signature is received
  ///     - `.PortalSigningApproved`: Triggered when signing is approved
  ///     - `.PortalSigningRejected`: Triggered when signing is rejected
  ///     - `.PortalConnectSigningRequested`: Triggered when Portal Connect requests signing
  ///     - `.PortalSigningRequested`: Triggered when signing is requested
  ///     - `.PortalGetSessionRequest`: Triggered for session requests
  ///     - `.PortalDappSessionRequested`: Triggered when a dApp requests a session
  ///     - `.PortalDappSessionApproved`: Triggered when a dApp session is approved
  ///     - `.PortalDappSessionRejected`: Triggered when a dApp session is rejected
  ///   - callback: The function to be called when the event occurs. The callback receives
  ///     the event data as its parameter.
  ///
  /// - Note: Unlike `on()`, this callback will only be executed once and then automatically
  ///   removed. For persistent event handling, use `on()` instead.
  public func once(event: Events, callback: @escaping (Any) -> Void) {
    _ = self.provider.once(event: event.rawValue, callback: callback)
  }

  /// Sends a blockchain request with the specified method and parameters.
  ///
  /// This method allows you to make RPC calls to various blockchain networks
  /// supported by Portal.
  ///
  /// - Parameters:
  ///   - chainId: A CAIP-2 Blockchain ID associated with the request.
  ///   - method: The string literal of your RPC method.
  ///   - params: An array of parameters for the request (either RPC parameters or a transaction if signing).
  ///   - connect: Optional `PortalConnect` object to use for the request.
  ///   - options: Optional request options: signature approval memo, gas sponsorship, trace ID, and an
  ///     idempotency key for `eth_sendTransaction`, `sol_signAndSendTransaction` and
  ///     `sol_signAndConfirmTransaction` (see `RequestOptions.idempotencyKey`).
  ///
  /// - Returns: A `PortalProviderResult` containing the response from the blockchain.
  ///
  /// - Throws:
  ///   - `PortalProviderError.invalidRequestParams` if andParams is nil
  ///   - `PortalIdempotencyError.invalidKey` for a malformed `options.idempotencyKey`, or
  ///     `.unsupportedTarget` for a key on `eth_sendRawTransaction` or `sol_sendTransaction`, before
  ///     the approval prompt
  ///   - `PortalMpcError` with `isIdempotencyRejection == true` when Portal refuses to broadcast a
  ///     key it has already seen
  ///   - Other blockchain-specific errors if the request fails
  ///
  /// - Note: Parameters are automatically converted to a format compatible with
  ///   blockchain RPC calls.
  public func request(chainId: String, method: PortalRequestMethod, params: [Any], options: RequestOptions? = nil) async throws -> PortalProviderResult {
    let anyCodableParams = params.map { param in
      AnyCodable(param)
    }

    return try await self.provider.request(chainId: chainId, method: method, params: anyCodableParams, connect: nil, options: options)
  }

  /// Signs and submits an EVM transaction via `eth_sendTransaction`, returning the transaction hash.
  /// - Parameters:
  ///   - transaction: The transaction to sign and submit.
  ///   - chainId: A CAIP-2 Blockchain ID associated with the transaction.
  /// - Returns: The transaction hash.
  private func signAndSendTransaction(_ transaction: ETHTransactionParam, chainId: String) async throws -> String {
    let response = try await self.request(chainId: chainId, method: .eth_sendTransaction, params: [transaction])
    guard let txHash = response.result as? String else {
      throw PortalClassError.invalidResponseTypeForRequest
    }
    return txHash
  }

  /// Signs EIP-712 typed data for a Yield.xyz Perps transaction with `eth_signTypedData_v4`.
  /// - Returns: The signature, or `nil` when the user declined the signing request.
  private func signPerpsTypedData(_ request: YieldXyzPerpsSignTypedDataRequest) async throws -> String? {
    do {
      let response = try await self.request(
        chainId: request.chainId,
        method: .eth_signTypedData_v4,
        params: [request.address, request.typedData]
      )
      guard let signature = response.result as? String else {
        throw PortalClassError.invalidResponseTypeForRequest
      }
      return signature
    } catch ProviderSigningError.userDeclinedApproval {
      return nil
    }
  }

  /// Signs and broadcasts a Yield.xyz Perps or Borrow transaction via `eth_sendTransaction`.
  /// - Returns: The hash `eth_sendTransaction` returned (a user operation hash for an
  ///   account-abstracted client), or `nil` when the user declined the signing request.
  private func signAndSendYieldXyzTransaction(
    _ transaction: ETHTransactionParam,
    chainId: String,
    idempotencyKey: String?
  ) async throws -> String? {
    do {
      let response = try await self.request(
        chainId: chainId,
        method: .eth_sendTransaction,
        params: [transaction],
        options: idempotencyKey.map { RequestOptions(idempotencyKey: $0) }
      )
      guard let txHash = response.result as? String else {
        throw PortalClassError.invalidResponseTypeForRequest
      }
      return txHash
    } catch ProviderSigningError.userDeclinedApproval {
      return nil
    }
  }

  /// Polls `eth_getTransactionReceipt` until the transaction is mined and confirmed.
  /// - Parameters:
  ///   - txHash: The transaction hash to wait for.
  ///   - chainId: A CAIP-2 Blockchain ID associated with the transaction.
  ///   - maxAttempts: The maximum number of polling attempts (default: 30).
  ///   - waitingInSeconds: The delay between attempts, in seconds (default: 2).
  /// - Returns: `.confirmed` on success, `.reverted` if the transaction was mined but reverted, or
  ///   `.timedOut` if no definitive receipt was obtained within `maxAttempts` (still pending or the
  ///   node was unreachable).
  /// - Throws: `CancellationError` if the surrounding task is cancelled, so callers can stop promptly;
  ///   `PortalCredentialError` or `PortalRequestsError.unauthorized` as soon as the session is
  ///   found to be invalid — a credential that cannot be resolved is not a transient RPC failure,
  ///   and polling on would only report a false `.timedOut` after `maxAttempts`.
  private func waitForTransactionConfirmation(
    txHash: String,
    chainId: String,
    maxAttempts: Int = 30,
    waitingInSeconds: Int = 2
  ) async throws -> LifiConfirmationResult {
    // Clamp so the nanosecond conversion is non-negative and can't overflow UInt64 for a very
    // large `waitingInSeconds`.
    let maxWaitingSeconds = Int(UInt64.max / 1_000_000_000)
    let waitingTimeInNanoSeconds = UInt64(min(max(0, waitingInSeconds), maxWaitingSeconds)) * 1_000_000_000

    for attempt in 0 ..< maxAttempts {
      try Task.checkCancellation()

      // Sleep only between attempts, not before the first check — the receipt may already be
      // available. Kept outside the do/catch below so cancellation propagates instead of retrying.
      if attempt > 0 {
        try await Task.sleep(nanoseconds: waitingTimeInNanoSeconds)
      }

      do {
        let response = try await self.request(chainId: chainId, method: .eth_getTransactionReceipt, params: [txHash])
        if let innerResponse = response.result as? EthTransactionResponse,
           let status = innerResponse.result?.status
        {
          return status == "0x1" ? .confirmed : .reverted
        }
        // No receipt yet; keep polling until mined.
      } catch is CancellationError {
        throw CancellationError()
      } catch let error as PortalCredentialError {
        // The session is gone (invalidated by a 401 elsewhere, or a host sign-out). Every further
        // tick would throw the same before touching the network; surface it now instead of
        // reporting a timed-out transaction a minute later.
        PortalLogger.shared.error("Portal.waitForTransactionConfirmation() - Credential unavailable (\(error.reason?.rawValue ?? "INVALID_API_KEY")); stopping the receipt poll.")
        throw error
      } catch PortalRequestsError.unauthorized {
        PortalLogger.shared.error("Portal.waitForTransactionConfirmation() - The RPC gateway rejected the credential; stopping the receipt poll.")
        throw PortalRequestsError.unauthorized
      } catch {
        // Transient RPC failure: log and retry rather than reporting a false revert.
        PortalLogger.shared.error("Portal.waitForTransactionConfirmation() - Error checking receipt: \(error.localizedDescription)")
      }
    }

    return .timedOut
  }

  public func getRpcUrl(forChainId: String) async -> String? {
    return try? self.provider.getRpcUrl(forChainId)
  }

  // MARK: - Wallet lifecycle helpers

  /// Retrieves the list of available backup methods that can be used for wallet recovery.
  ///
  /// This method checks all completed backup share pairs across wallets to determine which
  /// backup methods are available for recovery. The check can be performed for a specific
  /// blockchain or across all supported chains.
  ///
  /// - Parameter forChainId: Optional chain identifier
  ///   If nil, returns backup methods from all wallets.
  ///
  /// - Returns: An array of `BackupMethods` representing completed backups, which may include:
  ///   - `.GoogleDrive`: Google Drive backup
  ///   - `.iCloud`: iCloud backup
  ///   - `.Password`: Password-protected backup
  ///   - `.Passkey`: Passkey backup
  ///   - `.local`: Local backup
  ///
  /// - Throws:
  ///   - `PortalClassError.clientNotAvailable` if the client is not initialized
  ///   - When a specific chainId is provided:
  ///     - `PortalClassError.unsupportedChainId` if the chain's namespace is not supported
  ///     - `PortalClassError.noWalletFoundForChain` if no wallet exists for the specified chain
  ///
  /// - Note: The method only returns backup methods where the corresponding backup share pairs
  ///   have a status of `.completed`. Methods with incomplete or pending backups are excluded.
  ///   Each method appears at most once, in order of first appearance, even when several wallets
  ///   (for example the SECP256K1 and ED25519 wallets) are backed up with the same method.
  public func availableRecoveryMethods(_ forChainId: String? = nil) async throws -> [BackupMethods] {
    if let client = try await client {
      let wallets: [ClientResponseWallet]

      // Filter by chainId if one is provided
      if let chainId = forChainId {
        let chainIdParts = chainId.split(separator: ":").map(String.init)
        guard let namespace = PortalNamespace(rawValue: chainIdParts[0]), let curve = try await keychain.metadata?.namespaces[namespace] else {
          throw PortalClassError.unsupportedChainId(chainId)
        }
        let curveWallet = client.wallets.first { wallet in
          wallet.curve == curve
        }
        guard let wallet = curveWallet else {
          throw PortalClassError.noWalletFoundForChain(chainId)
        }

        wallets = [wallet]
      } else {
        wallets = client.wallets
      }

      var seen = Set<BackupMethods>()
      return wallets
        .flatMap { wallet in wallet.backupSharePairs }
        .filter { share in share.status == .completed }
        .map { share in share.backupMethod }
        .filter { method in seen.insert(method).inserted }
    }

    throw PortalClassError.clientNotAvailable
  }

  /// Checks whether a wallet exists with completed signing shares.
  ///
  /// This method verifies the existence of a wallet by checking for completed signing shares.
  /// The check can be performed for a specific blockchain or across all supported chains.
  ///
  /// - Parameter forChainId: Optional chain identifier.
  ///   If nil, checks for wallets across all chains.
  ///
  /// - Returns: A boolean value indicating whether a wallet exists:
  ///   - When chainId is provided:
  ///     - Returns true if a wallet exists for the specified chain and has at least one completed signing share
  ///     - Returns false if no wallet exists or if no signing shares are completed
  ///   - When chainId is nil:
  ///     - Returns true if any wallet exists and has at least one completed signing share
  ///     - Returns false if no wallets exist or if no signing shares are completed
  ///
  /// - Throws: `PortalClassError.clientNotAvailable` if the client is not initialized
  ///
  /// - Note: The method checks for the presence of signing shares with a status of `.completed`.
  ///   Incomplete or pending signing shares are not considered when determining wallet existence.
  public func doesWalletExist(_ forChainId: String? = nil) async throws -> Bool {
    if let client = try await client {
      // Filter by chainId if one is provided
      if let chainId = forChainId {
        let chainIdParts = chainId.split(separator: ":").map(String.init)
        if let namespace = PortalNamespace(rawValue: chainIdParts[0]), let curve = try await keychain.metadata?.namespaces[namespace] {
          let curveWallet = client.wallets.first { wallet in
            wallet.curve == curve
          }
          if let wallet = curveWallet {
            let share = wallet.signingSharePairs.first { signingShare in
              signingShare.status == .completed
            }

            return share != nil
          }
        }

        return false
      } else {
        let wallets = client.wallets
        let shares = client.wallets.map { wallet in
          wallet.signingSharePairs.first { signingShare in
            signingShare.status == .completed
          }
        }

        return wallets.count > 0 && shares.count > 0
      }
    }

    throw PortalClassError.clientNotAvailable
  }

  /// Checks whether a wallet has completed backups.
  ///
  /// This method verifies if backup shares have been successfully created and stored.
  /// The check can be performed for a specific blockchain or across all supported chains.
  ///
  /// - Parameter forChainId: Optional chain identifier.
  ///   If nil, checks backup status across all chains.
  ///
  /// - Returns: A boolean value indicating whether the wallet is backed up:
  ///   - When forChainId is provided:
  ///     - Returns true if a wallet exists for the specified chain and has at least one completed backup share
  ///     - Returns false if no wallet exists or if no backup shares are completed
  ///   - When forChainId is nil:
  ///     - Returns true if any wallet exists and has at least one completed backup share
  ///     - Returns false if no wallets exist or if no backup shares are completed
  ///
  /// - Throws: `PortalClassError.clientNotAvailable` if the client is not initialized
  ///
  /// - Note: The method only considers backup shares with a status of `.completed`.
  ///   Incomplete or pending backups are not considered when determining backup status.
  public func isWalletBackedUp(_ forChainId: String? = nil) async throws -> Bool {
    if let client = try await client {
      // Filter by chainId if one is provided
      if let chainId = forChainId {
        let chainIdParts = chainId.split(separator: ":").map(String.init)
        if let namespace = PortalNamespace(rawValue: chainIdParts[0]), let curve = try await keychain.metadata?.namespaces[namespace] {
          let curveWallet = client.wallets.first { wallet in
            wallet.curve == curve
          }
          if let wallet = curveWallet {
            let share = wallet.backupSharePairs.first { signingShare in
              signingShare.status == .completed
            }

            return share != nil
          }
        }

        return false
      } else {
        let wallets = client.wallets
        let shares = client.wallets.compactMap { wallet in
          wallet.backupSharePairs.first { signingShare in
            signingShare.status == .completed
          }
        }

        return wallets.count > 0 && shares.count > 0
      }
    }

    throw PortalClassError.clientNotAvailable
  }

  /// Checks whether wallet shares are present in the device's keychain.
  ///
  /// This method verifies if the signing shares required for wallet operations are stored
  /// in the device's local keychain. The check can be performed for a specific blockchain
  /// or across all supported chains.
  ///
  /// - Parameter forChainId: Optional chain identifier.
  ///   If nil, checks for any valid shares across all chains.
  ///
  /// - Returns: A boolean value indicating whether wallet shares exist on the device:
  ///   - When forChainId is provided:
  ///     - Returns true if shares exist for the specified chain
  ///     - Returns false if no shares are found for the chain
  ///   - When forChainId is nil:
  ///     - Returns true if any valid share exists (has non-empty ID)
  ///     - Returns false if no valid shares are found
  ///
  /// - Throws:
  ///   - `PortalClassError.invalidChainId` if the provided chain ID format is invalid
  ///   - `PortalClassError.unsupportedChainId` if the chain's namespace is not supported
  ///   - Various keychain-related errors if share retrieval fails
  ///
  /// - Note: This method checks for the physical presence of shares on the device,
  ///   regardless of their status. Use `doesWalletExist()` to verify if a wallet
  ///   is fully functional with completed shares.
  public func isWalletOnDevice(_ forChainId: String? = nil) async throws -> Bool {
    // get the shares from the keychain
    let shares: PortalKeychainClientShares
    do {
      shares = try await keychain.getShares()
    } catch {
      // if failed to get the shares from keychain, then there is no wallet on the device, then it is safe to return false.
      return false
    }

    // Filter by chainId if one is provided
    if let chainId = forChainId {
      let chainIdParts = chainId.split(separator: ":").map(String.init)

      guard chainIdParts.count > 0
      else {
        throw PortalClassError.invalidChainId(chainId)
      }

      guard let namespace = PortalNamespace(rawValue: chainIdParts[0]),
            let curve = try await keychain.metadata?.namespaces[namespace]
      else {
        throw PortalClassError.unsupportedChainId(chainId)
      }

      if let _ = shares[curve.rawValue] {
        return true
      }

      return false
    } else {
      let validShare = shares.values.first { share in
        !share.id.isEmpty
      }

      return validShare != nil
    }
  }

  /// Checks whether the wallet can be recovered using any available backup methods.
  ///
  /// This method verifies if there are any completed backup methods that could be used
  /// to recover the wallet. The check can be performed for a specific blockchain or
  /// across all supported chains.
  ///
  /// - Parameter forChainId: Optional CAIP-2 chain identifier (e.g., "eip155:1" for Ethereum mainnet,
  ///   "solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp" for Solana mainnet).
  ///   If nil, checks recovery options across all chains.
  ///
  /// - Returns: A boolean value indicating whether the wallet can be recovered:
  ///   - Returns true if at least one completed backup method is available
  ///   - Returns false if no completed backup methods are found
  ///
  /// - Throws:
  ///   - `PortalClassError.clientNotAvailable` if the client is not initialized
  ///   - `PortalClassError.unsupportedChainId` if the chain's namespace is not supported
  ///   - `PortalClassError.noWalletFoundForChain` if no wallet exists for the specified chain
  ///
  /// - Note: This method uses `availableRecoveryMethods()` internally to determine if
  ///   any completed backup methods exist.
  public func isWalletRecoverable(_ forChainId: String? = nil) async throws -> Bool {
    let availableRecoveryMethods = try await availableRecoveryMethods(forChainId)

    return availableRecoveryMethods.count > 0
  }

  /// Updates the currently active chain ID used by the provider.
  ///
  /// This function delegates the chain ID update to the underlying provider. After calling this,
  /// all subsequent requests will be directed to the specified chain.
  ///
  /// - Parameter newChainId: The new chain ID to switch to.
  ///
  /// - Note: This function does not establish a new connection to the chain. It only updates
  ///   the chain ID for subsequent requests. If a connection to the new chain is required,
  ///   use the `connect` parameter in the provider's `updateChain` method.
  ///
  /// - Example:
  ///   ```swift
  ///   updateChain(newChainId: "eip155:1") // Switches to Ethereum mainnet
  ///   ```
  public func updateChain(newChainId: String) {
    provider.updateChain(newChainId: newChainId, connect: nil)
  }

  // MARK: - Api helpers

  /// Retrieves token balances for the specified blockchain.
  ///
  /// This method fetches all token balances associated with the wallet on the
  /// specified blockchain network.
  ///
  /// - Parameter chainId: The chain identifier.
  ///
  /// - Returns: An array of `FetchedBalance` objects containing token balance information
  ///
  /// - Throws: Various API-related errors if the balance retrieval fails
  public func getBalances(_ chainId: String) async throws -> [FetchedBalance] {
    try await self.api.getBalances(chainId)
  }

  /// Retrieves a collection of assets (tokens and NFTs) for the specified blockchain.
  ///
  /// This method fetches all available assets associated with the wallet on the
  /// specified blockchain network, including both fungible tokens and NFTs.
  ///
  /// - Parameter chainId: The chain identifier.
  ///
  /// - Returns: An `AssetsResponse` object containing collections of both fungible
  ///   and non-fungible tokens
  ///
  /// - Throws: Various API-related errors if the asset retrieval fails
  ///
  /// - Note: For token balances only, use `getBalances(_:)`. For NFTs only, use `getNftAssets(_:)`.
  public func getAssets(_ chainId: String) async throws -> AssetsResponse {
    try await self.api.getAssets(chainId)
  }

  /// Retrieves backup share pairs for the wallet.
  ///
  /// This method fetches all backup share pairs, which represent the backup state of the wallet.
  /// The retrieval can be performed for a specific blockchain or across all supported chains.
  ///
  /// - Parameter chainId: Optional chain identifier.
  ///   If nil, retrieves backup shares for all chains.
  ///
  /// - Returns: An array of `FetchedSharePair` objects containing backup share information.
  ///   When no chainId is provided, returns a flattened array of backup shares from all wallets.
  ///
  /// - Throws:
  ///   - `PortalClassError.clientNotAvailable` if the client is not initialized
  ///   - When a specific chainId is provided:
  ///     - `PortalClassError.unsupportedChainId` if the chain's namespace is not supported
  ///     - `PortalClassError.noWalletFoundForChain` if no wallet exists for the specified chain
  ///   - Various API-related errors if share retrieval fails
  ///
  /// - Note: The method uses concurrent tasks to fetch shares from multiple wallets
  ///   when no specific chainId is provided, improving performance for multi-chain wallets.
  public func getBackupShares(_ chainId: String? = nil) async throws -> [FetchedSharePair] {
    guard let client = try await client else {
      throw PortalClassError.clientNotAvailable
    }

    // Handle specific chainId
    if let chainId {
      let namespaceString = chainId.split(separator: ":").map(String.init)[0]
      guard let namespace = PortalNamespace(rawValue: namespaceString) else {
        throw PortalClassError.unsupportedChainId(chainId)
      }
      guard let curve = try await keychain.metadata?.namespaces[namespace] else {
        throw PortalClassError.unsupportedChainId(chainId)
      }
      let wallet = client.wallets.first { wallet in
        wallet.curve == curve
      }
      guard let wallet else {
        throw PortalClassError.noWalletFoundForChain(chainId)
      }

      return try await self.api.getSharePairs(.backup, walletId: wallet.id)
    }

    let walletIds = client.wallets.map(\.id)
    var sharePairGroups: [[FetchedSharePair]] = []
    try await withThrowingTaskGroup(of: [FetchedSharePair].self) { group in
      for id in walletIds {
        group.addTask {
          try await self.api.getSharePairs(.backup, walletId: id)
        }
      }

      // Collect results as tasks complete
      for try await sharePairs in group {
        sharePairGroups.append(sharePairs)
      }
    }

    return sharePairGroups.flatMap { $0 }
  }

  /// Retrieves NFT assets for the specified blockchain.
  ///
  /// This method fetches all NFTs (Non-Fungible Tokens) owned by the wallet on the
  /// specified blockchain network.
  ///
  /// - Parameter chainId: The chain identifier.
  ///
  /// - Returns: An array of `NftAsset` objects containing NFT information
  ///
  /// - Throws: Various API-related errors if the NFT retrieval fails
  ///
  /// - Note: For fungible token balances, use `getBalances(_:)` instead.
  ///   For both NFTs and tokens, use `getAssets(_:)`.
  public func getNftAssets(_ chainId: String) async throws -> [NftAsset] {
    try await self.api.getNftAssets(chainId)
  }

  /// Retrieves signing share pairs for the wallet.
  ///
  /// This method fetches all signing share pairs, which are used for transaction signing.
  /// The retrieval can be performed for a specific blockchain or across all supported chains.
  ///
  /// - Parameter chainId: Optional chain identifier.
  ///   If nil, retrieves signing shares for all chains.
  ///
  /// - Returns: An array of `FetchedSharePair` objects containing signing share information.
  ///   When no chainId is provided, returns a flattened array of signing shares from all wallets.
  ///
  /// - Throws:
  ///   - `PortalClassError.clientNotAvailable` if the client is not initialized
  ///   - When a specific chainId is provided:
  ///     - `PortalClassError.unsupportedChainId` if the chain's namespace is not supported
  ///     - `PortalClassError.noWalletFoundForChain` if no wallet exists for the specified chain
  ///   - Various API-related errors if share retrieval fails
  ///
  /// - Note: The method uses concurrent tasks to fetch shares from multiple wallets
  ///   when no specific chainId is provided, improving performance for multi-chain wallets.
  public func getSigningShares(_ chainId: String? = nil) async throws -> [FetchedSharePair] {
    guard let client = try await client else {
      throw PortalClassError.clientNotAvailable
    }

    // Handle specific chainId
    if let chainId {
      let namespaceString = chainId.split(separator: ":").map(String.init)[0]
      guard let namespace = PortalNamespace(rawValue: namespaceString) else {
        throw PortalClassError.unsupportedChainId(chainId)
      }
      guard let curve = try await keychain.metadata?.namespaces[namespace] else {
        throw PortalClassError.unsupportedChainId(chainId)
      }
      let wallet = client.wallets.first { wallet in
        wallet.curve == curve
      }
      guard let wallet else {
        throw PortalClassError.noWalletFoundForChain(chainId)
      }

      return try await self.api.getSharePairs(.signing, walletId: wallet.id)
    }

    let walletIds = client.wallets.map(\.id)
    var sharePairGroups: [[FetchedSharePair]] = []
    try await withThrowingTaskGroup(of: [FetchedSharePair].self) { group in
      for id in walletIds {
        group.addTask {
          try await self.api.getSharePairs(.signing, walletId: id)
        }
      }

      // Collect results as tasks complete
      for try await sharePairs in group {
        sharePairGroups.append(sharePairs)
      }
    }

    return sharePairGroups.flatMap { $0 }
  }

  /// Retrieves transaction history for the specified blockchain.
  ///
  /// This method fetches a list of transactions associated with the wallet on the
  /// specified blockchain network. The results can be paginated and ordered.
  ///
  /// - Parameters:
  ///   - chainId: The chain identifier.
  ///   - limit: Optional maximum number of transactions to return.
  ///     If nil, returns all transactions.
  ///   - offset: Optional number of transactions to skip for pagination.
  ///     If nil, starts from the beginning.
  ///   - order: Optional `TransactionOrder` to specify the sort order of transactions `ASC` or `DESC`.
  ///
  /// - Returns: An array of `FetchedTransaction` objects containing transaction history
  ///
  /// - Throws: Various API-related errors if the transaction retrieval fails
  public func getTransactions(
    _ chainId: String,
    limit: Int? = nil,
    offset: Int? = nil,
    order: TransactionOrder? = nil
  ) async throws -> [FetchedTransaction] {
    try await self.api.getTransactions(chainId, limit: limit, offset: offset, order: order)
  }

  public func getTransactionDetails(chain: String, signature: String) async throws -> GetTransactionDetailsResponse {
    try await self.api.getTransactionDetails(chain: chain, signature: signature)
  }

  public func evaluateTransaction(
    chainId: String,
    transaction: EvaluateTransactionParam,
    operationType: EvaluateTransactionOperationType? = nil
  ) async throws -> BlockaidValidateTrxRes {
    return try await api.evaluateTransaction(
      chainId: chainId,
      transaction: transaction,
      operationType: operationType
    )
  }

  /// Constructs a Bitcoin P2WPKH transaction as a Partially Signed Bitcoin Transaction (PSBT).
  ///
  /// This method builds a Pay-to-Witness-Public-Key-Hash (P2WPKH) transaction for the Bitcoin network, preparing it for signing and broadcasting. It generates a PSBT that includes the transaction's raw hexadecimal representation and a list of signature hashes that need to be signed using `rawSign`. The resulting PSBT is used as input for `broadcastBitcoinP2wpkhTransaction` to submit the transaction to the network.
  ///
  /// - Parameters:
  ///   - chainId: The CAIP-2 chain identifier for the Bitcoin network (e.g., "bip122:000000000019d6689c085ae165831e93-p2wpkh" for Bitcoin Mainnet or "bip122:000000000933ea01ad0ee984209779ba-p2wpkh" for Bitcoin Testnet).
  ///   - params: The transaction parameters, encapsulated in a `BuildTransactionParam` struct, which includes:
  ///     - `to`: The recipient's Bitcoin address (must be a valid P2WPKH address, e.g., starting with `bc1q` or `tb1q`).
  ///     - `token`: The token to send, set to `"NATIVE"` for BTC (other tokens are not supported for Bitcoin P2WPKH).
  ///     - `amount`: The amount to send as a string, in BTC (e.g., `"0.001"` for 0.001 BTC).
  ///
  /// - Returns: A `BuildBitcoinP2wpkhTransactionResponse` containing:
  ///   - `transaction`: An object with:
  ///     - `rawTxHex`: The raw transaction hexadecimal string representing the PSBT.
  ///     - `signatureHashes`: An array of hexadecimal strings, each representing a hash that must be signed using `rawSign`.
  ///   - `metadata`: Additional transaction metadata.
  ///   - `error`: Error information if the transaction construction fails (nil on success).
  ///
  /// - Throws: API-related errors if the transaction construction fails (e.g., insufficient funds or network issues).
  ///
  /// - Note:
  ///   - The wallet must have a valid Bitcoin address with completed signing shares for the specified `chainId`. Use `doesWalletExist(_:)` to verify wallet existence.
  ///   - The `amount` does not include transaction fees, which are automatically calculated and deducted from the sender’s balance.
  ///   - After constructing the transaction, each `signatureHash` in the response must be signed using `rawSign` in the same order to produce valid signatures.
  ///   - The `rawTxHex` and signatures are required for broadcasting the transaction using `broadcastBitcoinP2wpkhTransaction`.
  ///   - Only native BTC transactions are supported; token transfers (e.g., ERC-20 equivalents) are not applicable to Bitcoin P2WPKH.
  public func buildBitcoinP2wpkhTransaction(chainId: String, params: BuildTransactionParam) async throws -> BuildBitcoinP2wpkhTransactionResponse {
    return try await api.buildBitcoinP2wpkhTransaction(chainId: chainId, params: params, traceId: nil)
  }

  /// Builds an EIP-155 compliant transaction for Ethereum-compatible chains.
  ///
  /// This method constructs a transaction object following the EIP-155 specification,
  /// which adds replay protection to Ethereum transactions.
  ///
  /// - Parameters:
  ///   - chainId: The chain identifier.
  ///   - params: Transaction parameters specified in `BuildTransactionParam`
  ///
  /// - Returns: A `BuildEip115TransactionResponse` containing the constructed transaction
  ///
  /// - Throws: Various API-related errors if the transaction building fails
  ///
  /// - Note: Only valid for EVM-compatible chains. For Solana transactions,
  ///   use `buildSolanaTransaction(_:params:)` instead.
  public func buildEip155Transaction(chainId: String, params: BuildTransactionParam) async throws -> BuildEip115TransactionResponse {
    return try await api.buildEip155Transaction(chainId: chainId, params: params, traceId: nil)
  }

  /// Builds a Solana transaction.
  ///
  /// This method constructs a transaction object compatible with the Solana blockchain.
  ///
  /// - Parameters:
  ///   - chainId: The chain identifier.
  ///   - params: Transaction parameters specified in `BuildTransactionParam`
  ///
  /// - Returns: A `BuildSolanaTransactionResponse` containing the constructed transaction
  ///
  /// - Throws: Various API-related errors if the transaction building fails
  ///
  /// - Note: Only valid for Solana chains. For EVM-compatible chains,
  ///   use `buildEip155Transaction(_:params:)` instead.
  public func buildSolanaTransaction(chainId: String, params: BuildTransactionParam) async throws -> BuildSolanaTransactionResponse {
    return try await api.buildSolanaTransaction(chainId: chainId, params: params, traceId: nil)
  }

  /// Broadcasts a Bitcoin P2WPKH transaction to the network.
  ///
  /// This method submits a signed Bitcoin Pay-to-Witness-Public-Key-Hash (P2WPKH) transaction to the specified Bitcoin network for processing. It is typically used after constructing a Partially Signed Bitcoin Transaction (PSBT) with `buildBitcoinP2wpkhTransaction` and signing its signature hashes using `rawSign`.
  ///
  /// - Parameters:
  ///   - chainId: The CAIP-2 chain identifier for the Bitcoin network (e.g., "bip122:000000000019d6689c085ae165831e93-p2wpkh" for Bitcoin Mainnet or "bip122:000000000933ea01ad0ee984209779ba-p2wpkh" for Bitcoin Testnet).
  ///   - params: The parameters required to broadcast the transaction, encapsulated in a `BroadcastParam` struct. It includes:
  ///     - `signatures`: An array of raw signatures corresponding to the signature hashes generated by `buildBitcoinP2wpkhTransaction`. Each signature is a hexadecimal string.
  ///     - `rawTxHex`: The raw transaction hexadecimal string (PSBT) generated by `buildBitcoinP2wpkhTransaction`.
  ///
  /// - Returns: A `BroadcastBitcoinP2wpkhTransactionResponse` containing:
  ///   - `data`: An object with the transaction hash (`txHash`) and other metadata (e.g., explorer URL if available).
  ///   - `metadata`: Additional transaction metadata.
  ///   - `error`: Error information if the broadcast fails (nil on success).
  ///
  /// - Throws: API-related errors if the broadcast request fails (e.g., network issues or invalid signatures).
  ///
  /// - Note:
  ///   - Ensure the `signatures` array matches the order and number of signature hashes returned by `buildBitcoinP2wpkhTransaction`.
  ///   - The `rawTxHex` must be the exact PSBT returned by `buildBitcoinP2wpkhTransaction` and must not be modified.
  ///   - This method requires a valid wallet with completed signing shares for the specified `chainId`. Use `doesWalletExist(_:)` to verify wallet existence.
  ///   - Broadcasting a transaction does not guarantee inclusion in a block; monitor the transaction hash for confirmation status.
  public func broadcastBitcoinP2wpkhTransaction(chainId: String, params: BroadcastParam) async throws -> BroadcastBitcoinP2wpkhTransactionResponse {
    return try await api.broadcastBitcoinP2wpkhTransaction(chainId: chainId, params: params, traceId: nil)
  }

  /// Retrieves the capabilities of the current wallet.
  ///
  /// This method fetches information about what features and operations are
  /// supported by the wallet, including supported chains and operations.
  ///
  /// - Returns: A `WalletCapabilitiesResponse` containing information about
  ///   supported wallet features and capabilities
  ///
  /// - Throws: Various API-related errors if the capabilities retrieval fails
  public func getWalletCapabilities() async throws -> WalletCapabilitiesResponse {
    return try await api.getWalletCapabilities()
  }

  /// Requests testnet assets (tokens/coins) for development and testing purposes.
  ///
  /// This method allows developers to receive test assets on supported testnet chains
  /// to facilitate development and testing of their applications.
  ///
  /// - Parameters:
  ///   - chainId: The CAIP-2 chain identifier (e.g., "eip155:11155111" for Ethereum Sepolia)
  ///   - params: Request parameters including:
  ///     - token: The token symbol to receive (e.g., "ETH" for Ethereum Sepolia)
  ///     - amount: The amount of tokens to request as a string (e.g. "0.01" is 0.01 Test ETH)
  ///
  /// - Returns: A `FundResponse` containing the transaction details and status
  ///
  /// - Throws: Various API-related errors if the funding request fails
  ///
  /// - Note: This method only works on testnet chains. Attempting to request
  ///   assets on mainnet chains will result in an error.
  public func receiveTestnetAsset(chainId: String, params: FundParams) async throws -> FundResponse {
    return try await api.fund(chainId: chainId, params: params)
  }

  /// Sends an asset (token) to a specified address.
  ///
  /// This method handles sending both native and token assets on supported chains. It automatically
  /// detects the chain type (EVM or Solana) and uses the appropriate transaction building and sending methods.
  ///
  /// - Parameters:
  ///   - chainId: The CAIP-2 chain identifier (e.g., "eip155:1" for Ethereum mainnet,
  ///     "solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp" for Solana mainnet)
  ///   - params: Transaction parameters including:
  ///     - to: The recipient's address
  ///     - token: The token to send (use "NATIVE" for chain's native token)
  ///     - amount: The amount to send as a string
  ///     - signatureApprovalMemo: Optional signature approval memo to use for the request.
  ///     - sponsorGas: Optional flag to `enable/disable` sponsor the gas,  to be used for the send asset request.
  ///     - idempotencyKey: Optional key that stops Portal from broadcasting the same transfer twice,
  ///       forwarded to `eth_sendTransaction` (EVM) or `sol_signAndSendTransaction` (Solana). Not
  ///       supported on Bitcoin. See `SendAssetParams.idempotencyKey` for how retries behave.
  ///
  /// - Returns: A SendAssetResponse containing:
  ///   - data: Transaction data including hash and explorer URL if successful
  ///   - metadata: Additional transaction metadata
  ///   - error: Error information if the transaction failed
  ///
  /// - Throws:
  ///   - `PortalIdempotencyError.invalidKey` for a malformed `params.idempotencyKey`, before the
  ///     transaction is built
  ///   - `PortalIdempotencyError.unsupportedTarget` for a `params.idempotencyKey` on a Bitcoin
  ///     chain, before the transaction is built
  ///   - `PortalMpcError` with `isIdempotencyRejection == true` when Portal refuses to broadcast a
  ///     key it has already seen
  ///   - Various errors if transaction building or sending fails
  ///
  /// - Note: Chain identifiers must follow CAIP-2 format (namespace:reference)
  public func sendAsset(chainId: String, params: SendAssetParams) async throws -> SendAssetResponse {
    // Validate required parameters
    guard !params.to.isEmpty, !params.token.isEmpty, !params.amount.isEmpty else {
      throw PortalClassError.invalidParameters("Missing required parameters: to, token, or amount")
    }

    // Get chain namespace
    let chainParts = chainId.split(separator: ":")
    guard chainParts.count == 2 else {
      throw PortalClassError.invalidChainId(chainId)
    }

    let namespace = PortalNamespace(rawValue: String(chainParts[0]))
    // A single trace ID is shared across all build/sign/broadcast requests for this operation.
    let traceId = params.traceId ?? generateTraceId()
    // Validated before any build request, so a malformed key fails without network I/O. The
    // provider validates the trimmed key again, which leaves it unchanged.
    let idempotencyKey = try params.idempotencyKey.map(validateIdempotencyKey)
    // Build the appropriate transaction based on chain type
    let transactionParam = BuildTransactionParam(
      to: params.to,
      token: params.token,
      amount: params.amount
    )

    switch namespace {
    case .eip155:
      // Build and send EVM transaction
      let transactionResponse = try await api.buildEip155Transaction(chainId: chainId, params: transactionParam, traceId: traceId)

      // Send the transaction using eth_sendTransaction
      let sendResponse = try await request(
        chainId: chainId,
        method: .eth_sendTransaction,
        params: [transactionResponse.transaction],
        options: RequestOptions(signatureApprovalMemo: params.signatureApprovalMemo, sponsorGas: params.sponsorGas, traceId: traceId, idempotencyKey: idempotencyKey)
      )

      guard let txHash = sendResponse.result as? String else {
        throw PortalClassError.invalidResponseTypeForRequest
      }

      // Construct and return response
      return SendAssetResponse(txHash: txHash)

    case .solana:
      // Build and send Solana transaction
      let transactionResponse = try await api.buildSolanaTransaction(chainId: chainId, params: transactionParam, traceId: traceId)

      // Send the transaction using sol_signAndSendTransaction
      let sendResponse = try await request(
        chainId: chainId,
        method: .sol_signAndSendTransaction,
        params: [transactionResponse.transaction],
        options: RequestOptions(signatureApprovalMemo: params.signatureApprovalMemo, sponsorGas: params.sponsorGas, traceId: traceId, idempotencyKey: idempotencyKey)
      )

      guard let txHash = sendResponse.result as? String else {
        throw PortalClassError.invalidResponseTypeForRequest
      }

      // Construct and return response
      return SendAssetResponse(txHash: txHash)

    case .bip122:
      // The inputs are raw-signed and the transaction is broadcast by its own request, neither of
      // which can carry the key, so refuse it before anything is built or signed.
      if idempotencyKey != nil {
        throw PortalIdempotencyError.unsupportedBitcoinSendAsset
      }

      // Ensure the chain is bitcoin p2wpkh
      guard PortalBlockchain.bitcoinP2wpkhChainIds.contains(chainId) else {
        throw PortalClassError.unsupportedChainId(chainId)
      }

      // Build the transaction
      let transactionResponse = try await api.buildBitcoinP2wpkhTransaction(chainId: chainId, params: transactionParam, traceId: traceId)

      // Raw sign each of the signature hashes of the partially-signed bitcoin tx (psbt)
      var signatures: [String] = []
      for signatureHash in transactionResponse.transaction.signatureHashes {
        let signResponse = try await rawSign(message: signatureHash, chainId: chainId, traceId: traceId)

        guard let signature = signResponse.result as? String else {
          throw PortalClassError.invalidResponseTypeForRequest
        }

        signatures.append(signature)
      }

      // Broadcast the transaction
      let broadcastResponse = try await api.broadcastBitcoinP2wpkhTransaction(
        chainId: chainId,
        params: BroadcastParam(signatures: signatures, rawTxHex: transactionResponse.transaction.rawTxHex),
        traceId: traceId
      )

      // Construct and return response
      return SendAssetResponse(txHash: broadcastResponse.data.txHash)

    default:
      throw PortalClassError.unsupportedChainId(chainId)
    }
  }

  /**********************************
   * Deprecated functions
   **********************************/

  /// Sends a blockchain request with the specified method and parameters.
  ///
  /// This method allows you to make RPC calls to various blockchain networks
  /// supported by Portal.
  ///
  /// - Parameters:
  ///   - chainId: The chain identifier.
  ///   - withMethod: The RPC method to call, specified using `PortalRequestMethod`
  ///   - andParams: Optional array of parameters for the RPC method. Must not be nil,
  ///     use an empty array if no parameters are needed.
  ///   - signatureApprovalMemo: Optional signature approval memo to use for the request.
  ///
  /// - Returns: A `PortalProviderResult` containing the response from the blockchain.
  ///
  /// - Throws:
  ///   - `PortalProviderError.invalidRequestParams` if andParams is nil
  ///   - Other blockchain-specific errors if the request fails
  ///
  /// - Note: Parameters are automatically converted to a format compatible with
  ///   blockchain RPC calls.
  /// - Warning: This function is deprecated. Use `request(chainId:method:params:options:)` instead.
  @available(*, deprecated, message: "Use request(chainId:method:params:options:) instead. Pass RequestOptions(signatureApprovalMemo: yourMemo) to provide the signature approval memo.")
  public func request(_ chainId: String, withMethod: PortalRequestMethod, andParams: [Any] = [], signatureApprovalMemo: String? = nil) async throws -> PortalProviderResult {
    let params = andParams.map { param in
      AnyCodable(param)
    }

    return try await self.provider.request(chainId: chainId, method: withMethod, params: params, connect: nil, options: RequestOptions(signatureApprovalMemo: signatureApprovalMemo))
  }

  @available(*, deprecated, renamed: "evaluateTransaction", message: "Please use evaluateTransaction().")
  public func simulateTransaction(_ chainId: String, from: Any) async throws -> SimulatedTransaction {
    let transaction = AnyCodable(from)
    return try await self.api.simulateTransaction(transaction, withChainId: chainId)
  }

  @available(*, deprecated, renamed: "backupWallet", message: "Please use the async implementation of backupWallet()")
  public func backupWallet(
    method: BackupMethods.RawValue,
    backupConfigs: BackupConfigs? = nil,
    completion: @escaping (Result<String>) -> Void,
    progress: ((MpcStatus) -> Void)? = nil
  ) {
    self.mpc.backup(method: method, backupConfigs: backupConfigs, completion: completion, progress: progress)
  }

  @available(*, deprecated, renamed: "createWallet", message: "Please use the async implementation of createWallet()")
  public func createWallet(
    completion: @escaping (Result<String>) -> Void,
    progress: ((MpcStatus) -> Void)? = nil
  ) {
    self.mpc.generate(completion: completion, progress: progress)
  }

  @available(*, deprecated, renamed: "recoverWallet", message: "Please use the async implementation of recoverWallet()")
  public func recoverWallet(
    cipherText: String,
    method: BackupMethods.RawValue,
    backupConfigs: BackupConfigs? = nil,
    completion: @escaping (Result<String>) -> Void,
    progress: ((MpcStatus) -> Void)? = nil
  ) {
    self.mpc.recover(cipherText: cipherText, method: method, backupConfigs: backupConfigs, completion: completion, progress: progress)
  }

  @available(*, deprecated, renamed: "eject", message: "Please use the async implementation of eject()")
  public func ejectPrivateKey(
    clientBackupCiphertext: String,
    method: BackupMethods.RawValue,
    backupConfigs: BackupConfigs? = nil,
    orgBackupShare: String,
    completion: @escaping (Result<String>) -> Void
  ) {
    self.mpc.ejectPrivateKey(clientBackupCiphertext: clientBackupCiphertext, method: method, backupConfigs: backupConfigs, orgBackupShare: orgBackupShare, completion: completion)
  }

  @available(*, deprecated, message: "Use request(chainId:method:params:options:) instead.")
  public func request(_ chainId: String, withMethod: PortalRequestMethod, andParams: [Any]?) async throws -> PortalProviderResult {
    guard let andParams = andParams else {
      throw PortalProviderError.invalidRequestParams
    }

    return try await self.request(chainId, withMethod: withMethod, andParams: andParams)
  }

  /// Sends a blockchain request with the specified method string and parameters.
  ///
  /// This method is an alternative version of `request(_:withMethod:andParams:)` that
  /// accepts a string method name instead of a `PortalRequestMethod` enum value.
  ///
  /// - Parameters:
  ///   - chainId: The chain identifier
  ///   - withMethod: The RPC method name as a string
  ///   - andParams: Array of parameters for the RPC method
  ///
  /// - Returns: A `PortalProviderResult` containing the response from the blockchain.
  ///
  /// - Throws:
  ///   - `PortalProviderError.unsupportedRequestMethod` if the method string is not a valid
  ///     `PortalRequestMethod`
  ///   - Other errors from the underlying `request(_:withMethod:andParams:)` call
  ///
  /// - Note: This is a convenience wrapper that converts the method string to a
  ///   `PortalRequestMethod` enum value before making the request.
  @available(*, deprecated, message: "Use request(chainId:method:params:options:) with PortalRequestMethod instead of String.")
  public func request(_ chainId: String, withMethod: String, andParams: [Any]) async throws -> PortalProviderResult {
    guard let method = PortalRequestMethod(rawValue: withMethod) else {
      throw PortalProviderError.unsupportedRequestMethod(withMethod)
    }

    return try await self.request(chainId, withMethod: method, andParams: andParams)
  }

  /// Emits an event with associated data through the provider.
  ///
  /// This method allows you to emit custom events that can be listened to
  /// using the `on()` and `once()` methods.
  ///
  /// - Parameters:
  ///   - event: The event type to emit. Supported events include:
  ///     - `.ChainChanged`: Emitted when the active blockchain changes
  ///     - `.PortalConnectChainChanged`: Emitted when Portal Connect chain changes
  ///     - `.Connect`: Emitted on successful connection
  ///     - `.ConnectError`: Emitted when a connection error occurs
  ///     - `.Disconnect`: Emitted on disconnection
  ///     - `.PortalSignatureReceived`: Emitted when a signature is received
  ///     - `.PortalSigningApproved`: Emitted when signing is approved
  ///     - `.PortalSigningRejected`: Emitted when signing is rejected
  ///     - `.PortalConnectSigningRequested`: Emitted when Portal Connect requests signing
  ///     - `.PortalSigningRequested`: Emitted when signing is requested
  ///     - `.PortalGetSessionRequest`: Emitted for session requests
  ///     - `.PortalDappSessionRequested`: Emitted when a dApp requests a session
  ///     - `.PortalDappSessionApproved`: Emitted when a dApp session is approved
  ///     - `.PortalDappSessionRejected`: Emitted when a dApp session is rejected
  ///   - data: Any data to be passed along with the event.
  ///
  /// - Note: The emitted event can be captured by any listeners registered
  ///   for that specific event type.
  @available(*, deprecated, message: "Use emit(_ event: Events, data: Any) instead")
  public func emit(_ event: Events.RawValue, data: Any) {
    _ = self.provider.emit(event: event, data: data)
  }

  /// Registers a callback to handle events emitted by the provider.
  ///
  /// This method sets up a persistent listener for a specific event type. The callback
  /// will be called every time the specified event is emitted.
  ///
  /// - Parameters:
  ///   - event: The event type to listen for. Supported events include:
  ///     - `.ChainChanged`: Triggered when the active blockchain changes
  ///     - `.PortalConnectChainChanged`: Triggered when Portal Connect chain changes
  ///     - `.Connect`: Triggered on successful connection
  ///     - `.ConnectError`: Triggered when a connection error occurs
  ///     - `.Disconnect`: Triggered on disconnection
  ///     - `.PortalSignatureReceived`: Triggered when a signature is received
  ///     - `.PortalSigningApproved`: Triggered when signing is approved
  ///     - `.PortalSigningRejected`: Triggered when signing is rejected
  ///     - `.PortalConnectSigningRequested`: Triggered when Portal Connect requests signing
  ///     - `.PortalSigningRequested`: Triggered when signing is requested
  ///     - `.PortalGetSessionRequest`: Triggered for session requests
  ///     - `.PortalDappSessionRequested`: Triggered when a dApp requests a session
  ///     - `.PortalDappSessionApproved`: Triggered when a dApp session is approved
  ///     - `.PortalDappSessionRejected`: Triggered when a dApp session is rejected
  ///   - callback: The function to be called when the event occurs. The callback receives
  ///     the event data as its parameter.
  ///
  /// - Note: The callback will continue to be called for all future events until explicitly
  ///   removed. For one-time event handling, use `once()` instead.
  @available(*, deprecated, message: "Use on(event: Events, callback: @escaping (Any) -> Void) instead")
  public func on(event: Events.RawValue, callback: @escaping (Any) -> Void) {
    _ = self.provider.on(event: event, callback: callback)
  }

  /// Registers a one-time callback to handle a single occurrence of an event.
  ///
  /// This method sets up a listener that will be triggered only once for the specified event type.
  /// After the event occurs and the callback is executed, the listener is automatically removed.
  ///
  /// - Parameters:
  ///   - event: The event type to listen for. Supported events include:
  ///     - `.ChainChanged`: Triggered when the active blockchain changes
  ///     - `.PortalConnectChainChanged`: Triggered when Portal Connect chain changes
  ///     - `.Connect`: Triggered on successful connection
  ///     - `.ConnectError`: Triggered when a connection error occurs
  ///     - `.Disconnect`: Triggered on disconnection
  ///     - `.PortalSignatureReceived`: Triggered when a signature is received
  ///     - `.PortalSigningApproved`: Triggered when signing is approved
  ///     - `.PortalSigningRejected`: Triggered when signing is rejected
  ///     - `.PortalConnectSigningRequested`: Triggered when Portal Connect requests signing
  ///     - `.PortalSigningRequested`: Triggered when signing is requested
  ///     - `.PortalGetSessionRequest`: Triggered for session requests
  ///     - `.PortalDappSessionRequested`: Triggered when a dApp requests a session
  ///     - `.PortalDappSessionApproved`: Triggered when a dApp session is approved
  ///     - `.PortalDappSessionRejected`: Triggered when a dApp session is rejected
  ///   - callback: The function to be called when the event occurs. The callback receives
  ///     the event data as its parameter.
  ///
  /// - Note: Unlike `on()`, this callback will only be executed once and then automatically
  ///   removed. For persistent event handling, use `on()` instead.
  @available(*, deprecated, message: "Use once(event: Events, callback: @escaping (Any) -> Void) instead")
  public func once(event: Events.RawValue, callback: @escaping (Any) -> Void) {
    _ = self.provider.once(event: event, callback: callback)
  }

  /// Provisions a wallet using backup data.
  ///
  /// This method recovers a wallet using provided backup data and configures it
  /// for use on this device.
  ///
  /// - Parameters:
  ///   - cipherText: The encrypted backup data used for wallet recovery
  ///   - method: The backup method used to store the wallet
  ///   - backupConfigs: Optional configuration for the backup method
  ///   - completion: Callback that receives the Result of the operation
  ///   - progress: Optional callback to track the provisioning progress.
  ///     The callback receives an `MpcStatus` object containing:
  ///     - `status`: The current operation being performed:
  ///       - `.readingShare`: Reading the stored share
  ///       - `.decryptingShare`: Decrypting the share
  ///       - `.parsingShare`: Parsing the share data
  ///       - `.generatingShare`: Generating the share data
  ///       - `.storingShare`: Saving the recovered share
  ///       - `.done`: Process completed
  ///     - `done`: Boolean indicating whether the whole operation is complete
  public func provisionWallet(
    cipherText: String,
    method: BackupMethods.RawValue,
    backupConfigs: BackupConfigs? = nil,
    completion: @escaping (Result<String>) -> Void,
    progress: ((MpcStatus) -> Void)? = nil
  ) {
    self.recoverWallet(cipherText: cipherText, method: method, backupConfigs: backupConfigs, completion: completion, progress: progress)
  }

  /// Estimates the gas required for an Ethereum transaction.
  ///
  /// This method calculates the estimated gas units needed to execute the
  /// specified Ethereum transaction.
  ///
  /// - Parameters:
  ///   - transaction: The Ethereum transaction parameters
  ///   - completion: Callback that receives the gas estimation result.
  ///     The callback is invoked with:
  ///     - A successful `RequestCompletionResult` containing the estimated gas amount
  ///     - An error if the estimation fails
  ///
  /// - Note: This is a convenience wrapper around the `eth_estimateGas` RPC method.
  ///   The estimate may vary from the actual gas used in the final transaction.
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethEstimateGas` instead")
  public func ethEstimateGas(
    transaction: ETHTransactionParam,
    completion: @escaping (Result<RequestCompletionResult>) -> Void
  ) {
    self.provider.request(payload: ETHRequestPayload(
      method: ETHRequestMethods.EstimateGas.rawValue,
      params: [transaction]
    ), completion: completion, connect: nil)
  }

  /// Retrieves the current gas price on the Ethereum network.
  ///
  /// This method fetches the current gas price in wei from the Ethereum network.
  ///
  /// - Parameter completion: Callback that receives the gas price result.
  ///   The callback is invoked with:
  ///   - A successful `RequestCompletionResult` containing the current gas price in wei
  ///   - An error if the price fetch fails
  ///
  /// - Note: This is a convenience wrapper around the `eth_gasPrice` RPC method.
  ///   Gas prices can be volatile and may change rapidly.
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethGasPrice` instead")
  public func ethGasPrice(
    completion: @escaping (Result<RequestCompletionResult>) -> Void
  ) {
    self.provider.request(payload: ETHRequestPayload(
      method: ETHRequestMethods.GasPrice.rawValue,
      params: []
    ), completion: completion, connect: nil)
  }

  /// Retrieves the ETH balance for the current wallet address.
  ///
  /// This method fetches the native ETH balance for the wallet's Ethereum address.
  ///
  /// - Parameter completion: Callback that receives the balance result.
  ///   The callback is invoked with:
  ///   - A successful `RequestCompletionResult` containing the balance in wei
  ///   - An error if the balance fetch fails
  ///
  /// - Note:
  ///   - This is a convenience wrapper around the `eth_getBalance` RPC method
  ///   - The balance is returned for the latest block
  ///   - Requires the wallet address to be available, otherwise returns
  ///     `PortalProviderError.noAddress`
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethGetBalance` instead")
  public func ethGetBalance(
    completion: @escaping (Result<RequestCompletionResult>) -> Void
  ) {
    guard let address = provider.address else {
      completion(Result(error: PortalProviderError.noAddress))
      return
    }
    self.provider.request(payload: ETHRequestPayload(
      method: ETHRequestMethods.GetBalance.rawValue,
      params: [address, "latest"]
    ), completion: completion, connect: nil)
  }

  /// Sends an Ethereum transaction to the network.
  ///
  /// This method broadcasts a signed Ethereum transaction to the network
  /// for processing.
  ///
  /// - Parameters:
  ///   - transaction: The Ethereum transaction parameters to be sent
  ///   - completion: Callback that receives the transaction result.
  ///     The callback is invoked with:
  ///     - A successful `TransactionCompletionResult` containing the transaction hash
  ///     - An error if the transaction fails to send
  ///
  /// - Note:
  ///   - This is a convenience wrapper around the `eth_sendTransaction` RPC method
  ///   - The transaction is automatically signed before being sent
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethSendTransaction` instead")
  public func ethSendTransaction(
    transaction: ETHTransactionParam,
    completion: @escaping (Result<TransactionCompletionResult>) -> Void
  ) {
    self.provider.request(payload: ETHTransactionPayload(
      method: ETHRequestMethods.SendTransaction.rawValue,
      params: [transaction]
    ), completion: completion, connect: nil)
  }

  /// Signs an Ethereum message using the wallet's private key.
  ///
  /// This method produces an Ethereum-specific signature for the provided message
  /// using the current wallet address.
  ///
  /// - Parameters:
  ///   - message: The message to be signed
  ///   - completion: Callback that receives the signing result.
  ///     The callback is invoked with:
  ///     - A successful `RequestCompletionResult` containing the signature
  ///     - An error if the signing fails
  ///
  /// - Note:
  ///   - This is a convenience wrapper around the `eth_sign` RPC method
  ///   - Requires the wallet address to be available, otherwise returns
  ///     `PortalProviderError.noAddress`
  ///   - Signs messages using the Ethereum personal message signing format
  ///     which adds a prefix to prevent signing arbitrary transactions
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethSign` instead")
  public func ethSign(message: String, completion: @escaping (Result<RequestCompletionResult>) -> Void) {
    guard let address = provider.address else {
      completion(Result(error: PortalProviderError.noAddress))
      return
    }

    self.provider.request(payload: ETHRequestPayload(
      method: ETHRequestMethods.Sign.rawValue,
      params: [
        address,
        message
      ]
    ), completion: completion, connect: nil)
  }

  /// Signs an Ethereum transaction without broadcasting it to the network.
  ///
  /// This method creates a cryptographic signature for an Ethereum transaction
  /// using the wallet's private key, but does not send it to the network.
  ///
  /// - Parameters:
  ///   - transaction: The Ethereum transaction parameters to be signed
  ///   - completion: Callback that receives the signing result.
  ///     The callback is invoked with:
  ///     - A successful `TransactionCompletionResult` containing the signed transaction
  ///     - An error if the signing fails
  ///
  /// - Note:
  ///   - This is a convenience wrapper around the `eth_signTransaction` RPC method
  ///   - Unlike `ethSendTransaction`, this method only signs the transaction and
  ///     returns the signed transaction data without broadcasting it
  ///   - The signed transaction can later be broadcast using `ethSendTransaction`
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethSignTransaction` instead")
  public func ethSignTransaction(
    transaction: ETHTransactionParam,
    completion: @escaping (Result<TransactionCompletionResult>) -> Void
  ) {
    self.provider.request(payload: ETHTransactionPayload(
      method: ETHRequestMethods.SignTransaction.rawValue,
      params: [transaction]
    ), completion: completion, connect: nil)
  }

  /// Signs typed data according to EIP-712 (v3) specification.
  ///
  /// This method signs structured data following the EIP-712 v3 standard,
  /// providing a more secure way to sign structured data in Ethereum applications.
  ///
  /// - Parameters:
  ///   - message: JSON-encoded string of the typed data to be signed,
  ///     must follow the EIP-712 schema
  ///   - completion: Callback that receives the signing result.
  ///     The callback is invoked with:
  ///     - A successful `RequestCompletionResult` containing the signature
  ///     - An error if the signing fails
  ///
  /// - Note:
  ///   - This is a convenience wrapper around the `eth_signTypedData_v3` RPC method
  ///   - Requires the wallet address to be available, otherwise returns
  ///     `PortalProviderError.noAddress`
  ///   - The message must be a properly formatted EIP-712 typed data structure
  ///   - For the latest version of typed data signing, consider using
  ///     `ethSignTypedData` (v4) instead
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethSignTypedDataV3` instead")
  public func ethSignTypedDataV3(
    message: String,
    completion: @escaping (Result<RequestCompletionResult>) -> Void
  ) {
    guard let address = provider.address else {
      completion(Result(error: PortalProviderError.noAddress))
      return
    }

    self.provider.request(payload: ETHRequestPayload(
      method: ETHRequestMethods.SignTypedDataV3.rawValue,
      params: [address, message]
    ), completion: completion, connect: nil)
  }

  /// Signs typed data according to EIP-712 (v4) specification.
  ///
  /// This method signs structured data following the latest EIP-712 v4 standard,
  /// providing the most secure and feature-complete way to sign structured data
  /// in Ethereum applications.
  ///
  /// - Parameters:
  ///   - message: JSON-encoded string of the typed data to be signed,
  ///     must follow the EIP-712 schema
  ///   - completion: Callback that receives the signing result.
  ///     The callback is invoked with:
  ///     - A successful `RequestCompletionResult` containing the signature
  ///     - A successful `RequestCompletionResult` containing the signature
  ///     - An error if the signing fails
  ///
  /// - Note:
  ///   - This is a convenience wrapper around the `eth_signTypedData_v4` RPC method
  ///   - Requires the wallet address to be available, otherwise returns
  ///     `PortalProviderError.noAddress`
  ///   - The message must be a properly formatted EIP-712 typed data structure
  ///   - This is the recommended method for signing typed data, as it includes
  ///     all improvements and security features from previous versions
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethSignTypedDataV4` instead")
  public func ethSignTypedData(
    message: String,
    completion: @escaping (Result<RequestCompletionResult>) -> Void
  ) {
    guard let address = provider.address else {
      completion(Result(error: PortalProviderError.noAddress))
      return
    }

    self.provider.request(payload: ETHRequestPayload(
      method: ETHRequestMethods.SignTypedDataV4.rawValue,
      params: [address, message]
    ), completion: completion, connect: nil)
  }

  /// Signs a message using the Ethereum personal message format.
  ///
  /// This method signs a message using the personal_sign format, which adds
  /// a prefix to prevent malicious DApps from tricking users into signing
  /// transactions.
  ///
  /// - Parameters:
  ///   - message: The message to be signed
  ///   - completion: Callback that receives the signing result.
  ///     The callback is invoked with:
  ///     - A successful `RequestCompletionResult` containing the signature
  ///     - An error if the signing fails
  ///
  /// - Note:
  ///   - This is a convenience wrapper around the `personal_sign` RPC method
  ///   - Requires the wallet address to be available, otherwise returns
  ///     `PortalProviderError.noAddress`
  ///   - The message is automatically prefixed with "\x19Ethereum Signed Message:\n"
  ///     before signing
  ///   - This method is commonly used by DApps for user authentication
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.personalSign` instead")
  public func personalSign(
    message: String,
    completion: @escaping (Result<RequestCompletionResult>) -> Void
  ) {
    guard let address = provider.address else {
      completion(Result(error: PortalProviderError.noAddress))
      return
    }

    self.provider.request(payload: ETHRequestPayload(
      method: ETHRequestMethods.PersonalSign.rawValue,
      params: [
        message,
        address
      ]
    ), completion: completion, connect: nil)
  }

  /// Generates raw signatures using the underlying key share without chain-specific formatting.
  ///
  /// This method allows you to create signatures that can be used with any blockchain
  /// that utilizes SECP256K1 or ED25519 cryptography, effectively making the Portal SDK
  /// chain-agnostic.
  ///
  /// - Parameters:
  ///   - message: The message to be signed
  ///   - chainId: The blockchain network identifier to use for signing
  ///
  /// - Returns: A PortalProviderResult containing the raw signature
  ///
  /// - Throws: Any error that might occur during the signing process
  ///
  /// - Note:
  ///   - Compatible with any blockchain using SECP256K1 or ED25519 cryptography
  ///   - Provides more flexibility for cross-chain applications
  ///   - The signature is generated directly from the underlying key share
  public func rawSign(
    message: String,
    chainId: String,
    signatureApprovalMemo: String? = nil,
    traceId: String?
  ) async throws -> PortalProviderResult {
    return try await self.provider.request(
      chainId: chainId,
      method: .rawSign,
      params: [AnyCodable(message)],
      connect: nil,
      options: RequestOptions(signatureApprovalMemo: signatureApprovalMemo, traceId: traceId)
    )
  }

  @available(*, deprecated, renamed: "request", message: "Please use the async/await implementation of request().")
  public func request(
    method: ETHRequestMethods.RawValue,
    params: [Any],
    completion: @escaping (Result<RequestCompletionResult>) -> Void
  ) {
    let encodedParams = params.map { param in
      AnyCodable(param)
    }
    self.provider.request(payload: ETHRequestPayload(
      method: method,
      params: encodedParams
    ), completion: completion, connect: nil)
  }

  // MARK: - Solana Methods

  /// Sends SOL tokens to a specified Solana address.
  ///
  /// This method constructs and sends a Solana transfer transaction for sending SOL
  /// tokens to another address.
  ///
  /// - Parameters:
  ///   - lamports: Amount of lamports to send (1 SOL = 1,000,000,000 lamports)
  ///   - to: The recipient's Solana address
  ///   - withChainId: The CAIP-2 chain identifier (e.g.,
  ///     "solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp" for Solana mainnet)
  ///
  /// - Returns: The transaction hash (signature) as a string
  ///
  /// - Throws:
  ///   - `PortalClassError.invalidChainId` if no chainId is invalid
  ///   - `PortalClassError.unsupportedChainId` if chainId namespace was not solana
  ///   - `PortalSolError.failedToGetTransactionHash` if transaction signing/sending fails
  ///
  /// - Note:
  ///   - The wallet must have a Solana address. Run generate or recover if needed.
  ///   - The transaction is automatically signed and sent to the network
  ///   - The fee is paid by the sender's address
  /// - Deprecated: Use `sendAsset()` instead.
  @available(*, deprecated, renamed: "sendAsset", message: "Please use sendAsset().")
  public func sendSol(_ lamports: UInt64, to: String, withChainId chainId: String) async throws -> String {
    guard chainId.split(separator: ":").count > 0 else {
      throw PortalClassError.invalidChainId(chainId)
    }

    let namespaceString = chainId.split(separator: ":").map(String.init)[0]
    guard let namespace = PortalNamespace(rawValue: namespaceString),
          namespace == .solana
    else {
      throw PortalClassError.unsupportedChainId(chainId)
    }

    let sol = (Double(lamports) / 1_000_000_000.0) // convert lamport to solana
    let solString = String(format: "%.9f", sol)

    let transactionParam = BuildTransactionParam(
      to: to,
      token: "NATIVE",
      amount: solString
    )

    // Build the transaction using Portal
    let txDetails = try await buildSolanaTransaction(
      chainId: chainId,
      params: transactionParam
    )

    // Sign the transaction
    let response = try await request(
      chainId,
      withMethod: .sol_signAndSendTransaction,
      andParams: [txDetails.transaction]
    )

    // Obtain the transaction hash.
    guard let txHash = response.result as? String else {
      throw PortalSolError.failedToGetTransactionHash
    }

    return txHash
  }

  /// Set the chainId on the instance and update MPC and Provider chainId
  /// - Parameters:
  ///   - to: The chainId to use for processing wallet transactions
  /// - Returns: Void
  @available(*, deprecated, renamed: "REMOVED", message: "The PortalProvider class will be chain agnostic very soon. Please update to the chainId-specific implementations of all Provider helper methods as this function will be removed in the future.")
  public func setChainId(to: Int) throws {
    _ = try self.provider.setChainId(value: to, connect: nil)
  }

  /****************************************
   * Keychain Helper Methods
   ****************************************/

  @available(*, deprecated, renamed: "REMOVED", message: "The PortalKeychain now manages metadata internally based on Portal's server state. This function will be removed in the future.")
  public func deleteAddress() throws {
    try self.keychain.deleteAddress()
  }

  @available(*, deprecated, renamed: "deleteShares", message: "The Portal SDK is now multi-wallet. Please update to the multi-wallet-compatible deleteShares() as this function will be removed in the future.")
  public func deleteSigningShare() throws {
    try self.keychain.deleteSigningShare()
  }

  /****************************************
   * Portal Connect Helper Methods
   ****************************************/

  /// Creates an instance of Portal Connect for remote transaction signing.
  ///
  /// This method instantiates a Portal Connect object that enables remote
  /// transaction signing capabilities using WebSocket communication.
  ///
  /// - Parameter webSocketServer: The WebSocket server hostname to connect to.
  ///   Defaults to "connect.portalhq.io"
  ///
  /// - Returns: A configured `PortalConnect` instance
  ///
  /// - Throws: Various initialization errors if Portal Connect setup fails
  ///
  /// - Note:
  ///   - Uses the current Portal instance's configuration for setup
  ///   - If no chainId is set, defaults to Sepolia testnet (11155111)
  ///   - The WebSocket server must be accessible from the client device
  public func createPortalConnectInstance(
    webSocketServer: String = "connect.portalhq.io"
  ) throws -> PortalConnect {
    try PortalConnect(
      credentials: self.credentials,
      chainId: self.provider.chainId ?? 11_155_111,
      keychain: self.keychain,
      rpcConfig: self.rpcConfig,
      featureFlags: self.featureFlags,
      webSocketServer: webSocketServer,
      autoApprove: self.autoApprove,
      apiHost: self.apiHost,
      mpcHost: self.mpcHost,
      version: self.version
    )
  }

  private static func buildDefaultRpcConfig(_ apiHost: String) -> [String: String] {
    [
      "eip155:1": "https://\(apiHost)/rpc/v1/eip155/1", // Ethereum Mainnet
      "eip155:137": "https://\(apiHost)/rpc/v1/eip155/137", // Polygon Mainnet
      "eip155:8453": "https://\(apiHost)/rpc/v1/eip155/8453", // Base Mainnet
      "eip155:42161": "https://\(apiHost)/rpc/v1/eip155/42161", // Arbitrum One
      "eip155:80002": "https://\(apiHost)/rpc/v1/eip155/80002", // Polygon Amoy
      "eip155:84532": "https://\(apiHost)/rpc/v1/eip155/84532", // Base Testnet
      "eip155:11155111": "https://\(apiHost)/rpc/v1/eip155/11155111", // Ethereum Sepolia
      "eip155:143": "https://\(apiHost)/rpc/v1/eip155/143", // Monad Mainnet
      "eip155:10143": "https://\(apiHost)/rpc/v1/eip155/10143", // Monad Testnet
      "solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp": "https://\(apiHost)/rpc/v1/solana/5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp", // Solana Mainnet
      "solana:EtWTRABZaYq6iMfeYKouRu166VU2xqa1": "https://\(apiHost)/rpc/v1/solana/EtWTRABZaYq6iMfeYKouRu166VU2xqa1" // Solana Devnet
    ]
  }
}

extension Portal: EvmAccountTypePortalDependency {}

extension Portal: YieldXyzPortalDependency {}

/*****************************************
 * Supporting Enums & Structs
 *****************************************/

enum PortalClassError: LocalizedError, Equatable {
  case clientNotAvailable
  case noWalletFoundForChain(String)
  case unsupportedChainId(String)
  case cannotCreateWallet
  case cannotRecoverWallet
  case invalidChainId(String)
  case invalidResponseTypeForRequest
  case invalidParameters(String)
}

enum PortalProviderError: LocalizedError, Equatable {
  case invalidChainId(_ message: String)
  case invalidRequestParams
  case invalidRpcResponse
  case noAddress
  case noRpcUrlFoundForChainId(_ message: String)
  case noSignatureFoundInSignResult
  case unableToEncodeParams
  case unsupportedRequestMethod(_ message: String)
}

/// The list of backup methods for PortalSwift.
public enum BackupMethods: String, Codable {
  case GoogleDrive = "GDRIVE"
  case iCloud = "ICLOUD"
  case local = "CUSTOM"
  case Password = "PASSWORD"
  case Passkey = "PASSKEY"
  case Firebase = "FIREBASE"
  case Unknown = "UNKNOWN"

  init?(fromString: String) {
    self.init(rawValue: fromString)
  }
}

/// The list of Google Drive backup options.
public enum GDriveBackupOption: Equatable {
  case appDataFolder
  case appDataFolderWithFallback
  case gdriveFolder(folderName: String)
}

/// Gateway URL errors.
public enum PortalArgumentError: LocalizedError {
  case invalidGatewayConfig
  case noGatewayConfigForChain(chainId: Int)
  case versionNoLongerSupported(message: String)
  case unableToGetClient
}

public enum PortalCurve: String, Codable {
  case ED25519
  case SECP256K1
}

public enum PortalNamespace: String, Codable {
  case eip155
  case solana
  case bip122
  case stellar
  case tron
  case xrpl
}

public enum PortalSharePairStatus: String, Codable {
  case completed
  case incomplete
}

public enum PortalSharePairType: String, Codable {
  case backup
  case signing
}

public enum PortalSolError: LocalizedError {
  case failedToGetTransactionHash
}

// MARK: - Delegations

extension Portal {
  /// Default signer for high-level delegation submit flows.
  ///
  /// Maps a `DelegationTransaction` to the appropriate provider request (EVM `eth_sendTransaction`
  /// or Solana `sol_signAndSendTransaction`), broadcasts it, and returns the transaction hash.
  ///
  /// Returns an empty string when the provider result is not a hash so that the caller
  /// (`Delegations.executeAndTrack`) can raise `DelegationsError.invalidTransactionHash` with the
  /// correct transaction index rather than a hardcoded index of 0.
  private func signDelegationTransaction(_ transaction: DelegationTransaction, chainId: String) async throws -> String {
    let method: PortalRequestMethod
    let params: [Any]
    switch transaction {
    case let .evm(tx):
      var dict: [String: String] = ["from": tx.from, "to": tx.to]
      if let data = tx.data { dict["data"] = data }
      if let value = tx.value { dict["value"] = value }
      method = .eth_sendTransaction
      params = [dict]
    case let .solana(encoded):
      method = .sol_signAndSendTransaction
      params = [encoded]
    }
    let result = try await request(chainId: chainId, method: method, params: params, options: nil)
    // Return an empty string when the provider result is not a hash so that the caller
    // (`Delegations.executeAndTrack`) can raise `DelegationsError.invalidTransactionHash` with the
    // correct transaction index rather than a hardcoded index of 0.
    return result.result as? String ?? ""
  }
}
