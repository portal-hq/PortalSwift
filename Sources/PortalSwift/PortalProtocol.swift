//
//  PortalProtocol.swift
//  PortalSwift
//
//  Created by Ahmed Ragab on 31/01/2025.
//
import AuthenticationServices
import UIKit

public protocol PortalProtocol {
  // Properties
  var addresses: [PortalNamespace: String?] { get async throws }
  var client: ClientResponse? { get async throws }
  var chainId: Int? { get }
  var api: PortalApiProtocol { get }
  var autoApprove: Bool { get }
  var gatewayConfig: [Int: String] { get set }
  var provider: PortalProviderProtocol { get }
  var rpcConfig: [String: String] { get set }
  /// The credential the instance authenticates with; the replacement for the deprecated
  /// `apiKey`. Exposed on the protocol so a host holding the abstraction can act on that
  /// deprecation: read the current token with `try credentials.getToken()`.
  var credentials: PortalCredentials { get }
  /// The Client API Key the instance was built with, or `""` when it was built with
  /// `credentials`. Deprecated on the protocol too so a host reading it through the
  /// abstraction gets the same warning it would get from `Portal` directly.
  @available(*, deprecated, message: "Read the credential through `try credentials.getToken()`. Returns the Client API Key only when Portal was constructed with one, and \"\" when constructed with credentials, so it is not a reliable source of authentication.")
  var apiKey: String { get }
  var yield: Yield { get }
  var ramps: Ramps { get }
  var trading: Trading { get }
  var perps: Perps { get }
  var borrow: Borrow { get }
  var predictionMarkets: PredictionMarkets { get }
  var security: Security { get }
  var delegations: DelegationsProtocol { get }
  var evmAccountType: EvmAccountTypeProtocol { get }

  // Deprecated Properties
  @available(*, deprecated, renamed: "addresses", message: "Please use the async getter for `addresses`")
  var address: String? { get }

  // Initializers
  init(
    _ apiKey: String,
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
  ) throws

  // Deprecated Initializer
  @available(*, deprecated, renamed: "Portal", message: "We've updated our constructor to be more streamlined and support multiple wallets. Please see the migration guide at https://docs.portalhq.io/resources/migrating-from-v3-to-v4/")
  init(
    apiKey: String,
    backup: BackupOptions,
    chainId: Int,
    keychain: PortalKeychainProtocol,
    gatewayConfig: [Int: String],
    isSimulator: Bool,
    version: String,
    autoApprove: Bool,
    apiHost: String,
    mpcHost: String,
    featureFlags: FeatureFlags?
  ) throws

  // Public functions
  func setLogLevel(_ level: PortalLogLevel)
  func registerBackupMethod(_ method: BackupMethods, withStorage: PortalStorage)
  func setGDriveConfiguration(clientId: String, backupOption: GDriveBackupOption) throws
  func setGDriveView(_ view: UIViewController) throws
  @available(iOS 16, *)
  func setPasskeyAuthenticationAnchor(_ anchor: ASPresentationAnchor) throws
  @available(iOS 16, *)
  func setPasskeyConfiguration(relyingParty: String, webAuthnHost: String) throws
  func setPassword(_ value: String) throws
  func setPasskeyPrfUser(_ user: PasskeyPrfUser?) throws
  func backupWallet(_ method: BackupMethods, usingProgressCallback: ((MpcStatus) -> Void)?) async throws -> (cipherText: String, storageCallback: () async throws -> Void)
  func backupWalletWithResult(_ method: BackupMethods, usingProgressCallback: ((MpcStatus) -> Void)?) async throws -> PortalBackupWalletResult
  func createWallet(usingProgressCallback: ((MpcStatus) -> Void)?) async throws -> PortalCreateWalletResponse
  func createSolanaWallet(usingProgressCallback: ((MpcStatus) -> Void)?) async throws -> String
  func eject(_ method: BackupMethods, withCipherText: String?, andOrganizationBackupShare: String?) async throws -> String
  func ejectPrivateKeys(_ method: BackupMethods, withCipherText: String?, andOrganizationBackupShare: String?, andOrganizationSolanaBackupShare: String?) async throws -> [PortalNamespace: String]
  func recoverWallet(_ method: BackupMethods, withCipherText: String?, usingProgressCallback: ((MpcStatus) -> Void)?) async throws -> PortalRecoverWalletResponse
  func generateSolanaWalletAndBackupShares(_ method: BackupMethods, usingProgressCallback: ((MpcStatus) -> Void)?) async throws -> (solanaAddress: String, cipherText: String, storageCallback: () async throws -> Void)
  func deleteShares() async throws
  func getAddress(_ forChainId: String) async -> String?
  func getAddresses() async throws -> [PortalNamespace: String?]
  func emit(_ event: Events, data: Any)
  func on(event: Events, callback: @escaping (Any) -> Void)
  func once(event: Events, callback: @escaping (Any) -> Void)
  func request(chainId: String, method: PortalRequestMethod, params: [Any], options: RequestOptions?) async throws -> PortalProviderResult
  func getRpcUrl(forChainId: String) async -> String?
  func availableRecoveryMethods(_ forChainId: String?) async throws -> [BackupMethods]
  func doesWalletExist(_ forChainId: String?) async throws -> Bool
  func isWalletBackedUp(_ forChainId: String?) async throws -> Bool
  func isWalletOnDevice(_ forChainId: String?) async throws -> Bool
  func isWalletRecoverable(_ forChainId: String?) async throws -> Bool
  func getBalances(_ chainId: String) async throws -> [FetchedBalance]
  func getAssets(_ chainId: String) async throws -> AssetsResponse
  func getBackupShares(_ chainId: String?) async throws -> [FetchedSharePair]
  func getNftAssets(_ chainId: String) async throws -> [NftAsset]
  func getSigningShares(_ chainId: String?) async throws -> [FetchedSharePair]
  func getTransactions(_ chainId: String, limit: Int?, offset: Int?, order: TransactionOrder?) async throws -> [FetchedTransaction]
  func getTransactionDetails(chain: String, signature: String) async throws -> GetTransactionDetailsResponse
  func evaluateTransaction(chainId: String, transaction: EvaluateTransactionParam, operationType: EvaluateTransactionOperationType?) async throws -> BlockaidValidateTrxRes
  func buildEip155Transaction(chainId: String, params: BuildTransactionParam) async throws -> BuildEip115TransactionResponse
  func buildSolanaTransaction(chainId: String, params: BuildTransactionParam) async throws -> BuildSolanaTransactionResponse
  func buildBitcoinP2wpkhTransaction(chainId: String, params: BuildTransactionParam) async throws -> BuildBitcoinP2wpkhTransactionResponse
  func broadcastBitcoinP2wpkhTransaction(chainId: String, params: BroadcastParam) async throws -> BroadcastBitcoinP2wpkhTransactionResponse
  func getWalletCapabilities() async throws -> WalletCapabilitiesResponse
  func provisionWallet(cipherText: String, method: BackupMethods.RawValue, backupConfigs: BackupConfigs?, completion: @escaping (Result<String>) -> Void, progress: ((MpcStatus) -> Void)?)
  func rawSign(message: String, chainId: String, signatureApprovalMemo: String?, traceId: String?) async throws -> PortalProviderResult
  func receiveTestnetAsset(chainId: String, params: FundParams) async throws -> FundResponse
  func sendAsset(chainId: String, params: SendAssetParams) async throws -> SendAssetResponse
  func updateChain(newChainId: String)
  func gDriveSignOut() throws

  // Session lifecycle
  /// Ends the session the instance was constructed with; see `Portal.clearSession()`. Has a
  /// default no-op implementation so conformers written before sessions existed still compile.
  func clearSession() async throws
  /// Runs `listener` once when the backend rejects the instance's credential; see
  /// `Portal.onSessionInvalidated(_:)`. Has a default implementation returning
  /// `PortalSessionInvalidationHandle.spent` so conformers without a session still compile.
  @discardableResult
  func onSessionInvalidated(_ listener: @escaping @MainActor () -> Void) -> PortalSessionInvalidationHandle

  // Deprecated functions
  @available(*, deprecated, renamed: "request", message: "Please use the async/await implementation of request().")
  func request(method: ETHRequestMethods.RawValue, params: [Any], completion: @escaping (Result<RequestCompletionResult>) -> Void)
  @available(*, deprecated, message: "Use setGDriveConfiguration(clientId:backupOption:) instead.")
  func setGDriveConfiguration(clientId: String, folderName: String) throws
  @available(*, deprecated, renamed: "evaluateTransaction", message: "Please use evaluateTransaction().")
  func simulateTransaction(_ chainId: String, from: Any) async throws -> SimulatedTransaction
  @available(*, deprecated, renamed: "backupWallet", message: "Please use the async implementation of backupWallet()")
  func backupWallet(method: BackupMethods.RawValue, backupConfigs: BackupConfigs?, completion: @escaping (Result<String>) -> Void, progress: ((MpcStatus) -> Void)?)
  @available(*, deprecated, renamed: "createWallet", message: "Please use the async implementation of createWallet()")
  func createWallet(completion: @escaping (Result<String>) -> Void, progress: ((MpcStatus) -> Void)?)
  @available(*, deprecated, renamed: "recoverWallet", message: "Please use the async implementation of recoverWallet()")
  func recoverWallet(cipherText: String, method: BackupMethods.RawValue, backupConfigs: BackupConfigs?, completion: @escaping (Result<String>) -> Void, progress: ((MpcStatus) -> Void)?)
  @available(*, deprecated, renamed: "eject", message: "Please use the async implementation of eject()")
  func ejectPrivateKey(clientBackupCiphertext: String, method: BackupMethods.RawValue, backupConfigs: BackupConfigs?, orgBackupShare: String, completion: @escaping (Result<String>) -> Void)
  @available(*, deprecated, message: "Use request(chainId:method:params:options:) instead.")
  func request(_ chainId: String, withMethod: PortalRequestMethod, andParams: [Any]?) async throws -> PortalProviderResult
  @available(*, deprecated, message: "Use request(chainId:method:params:options:) with PortalRequestMethod instead of String.")
  func request(_ chainId: String, withMethod: String, andParams: [Any]) async throws -> PortalProviderResult
  @available(*, deprecated, renamed: "REMOVED", message: "The PortalProvider class will be chain agnostic very soon. Please update to the chainId-specific implementations of all Provider helper methods as this function will be removed in the future.")
  func setChainId(to: Int) throws
  @available(*, deprecated, renamed: "REMOVED", message: "The PortalKeychain now manages metadata internally based on Portal's server state. This function will be removed in the future.")
  func deleteAddress() throws
  @available(*, deprecated, renamed: "deleteShares", message: "The Portal SDK is now multi-wallet. Please update to the multi-wallet-compatible deleteShares() as this function will be removed in the future.")
  func deleteSigningShare() throws
  @available(*, deprecated, renamed: "sendAsset", message: "Please use sendAsset().")
  func sendSol(_ lamports: UInt64, to: String, withChainId chainId: String) async throws -> String
  @available(*, deprecated, message: "Use emit(_ event: Events, data: Any) instead")
  func emit(_ event: Events.RawValue, data: Any)
  @available(*, deprecated, message: "Use on(event: Events, callback: @escaping (Any) -> Void) instead")
  func on(event: Events.RawValue, callback: @escaping (Any) -> Void)
  @available(*, deprecated, message: "Use once(event: Events, callback: @escaping (Any) -> Void) instead")
  func once(event: Events.RawValue, callback: @escaping (Any) -> Void)
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethEstimateGas` instead")
  func ethEstimateGas(transaction: ETHTransactionParam, completion: @escaping (Result<RequestCompletionResult>) -> Void)
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethGasPrice` instead")
  func ethGasPrice(completion: @escaping (Result<RequestCompletionResult>) -> Void)
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethGetBalance` instead")
  func ethGetBalance(completion: @escaping (Result<RequestCompletionResult>) -> Void)
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethSendTransaction` instead")
  func ethSendTransaction(transaction: ETHTransactionParam, completion: @escaping (Result<TransactionCompletionResult>) -> Void)
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethSign` instead")
  func ethSign(message: String, completion: @escaping (Result<RequestCompletionResult>) -> Void)
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethSignTransaction` instead")
  func ethSignTransaction(transaction: ETHTransactionParam, completion: @escaping (Result<TransactionCompletionResult>) -> Void)
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethSignTypedDataV3` instead")
  func ethSignTypedDataV3(message: String, completion: @escaping (Result<RequestCompletionResult>) -> Void)
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.ethSignTypedDataV4` instead")
  func ethSignTypedData(message: String, completion: @escaping (Result<RequestCompletionResult>) -> Void)
  @available(*, deprecated, message: "Use `request(_:withMethod:andParams:)` with `PortalRequestMethod.personalSign` instead")
  func personalSign(message: String, completion: @escaping (Result<RequestCompletionResult>) -> Void)
  @available(*, deprecated, message: "Use request(chainId:method:params:options:) instead. Pass RequestOptions(signatureApprovalMemo: yourMemo) to provide the signature approval memo.")
  func request(_ chainId: String, withMethod: PortalRequestMethod, andParams: [Any], signatureApprovalMemo: String?) async throws -> PortalProviderResult
}

// Proxy functions to avoid releasing breaking changes after adding new params
public extension PortalProtocol {
  /// Default for conformers written before Passkey PRF (API-key-only wrappers and test doubles).
  func setPasskeyPrfUser(_: PasskeyPrfUser?) throws {
    throw MpcError.backupMethodNotRegistered("Could not find an instance of `PasskeyPrfStorage`. Please use `portal.registerBackupMethod()`")
  }

  init(
    _ apiKey: String,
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
    passwords: PasswordStorage?
  ) throws {
    try self.init(
      apiKey,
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
      maxPresignaturesPerCurve: [.SECP256K1: 3]
    )
  }

  func rawSign(message: String, chainId: String) async throws -> PortalProviderResult {
    return try await rawSign(message: message, chainId: chainId, signatureApprovalMemo: nil, traceId: nil)
  }

  /// Backward-compatible overload preserving the original call shape (without `traceId`).
  func rawSign(message: String, chainId: String, signatureApprovalMemo: String?) async throws -> PortalProviderResult {
    return try await rawSign(message: message, chainId: chainId, signatureApprovalMemo: signatureApprovalMemo, traceId: nil)
  }

  @available(*, deprecated, message: "Use request(chainId:method:params:options:) instead.")
  func request(_ chainId: String, withMethod: PortalRequestMethod, andParams: [Any]) async throws -> PortalProviderResult {
    return try await request(chainId: chainId, method: withMethod, params: andParams, options: nil)
  }

  /// Default for conformers that hold no session (API-key-only wrappers and test doubles):
  /// there is nothing to clear, so this is a no-op rather than a compile error for them.
  func clearSession() async throws {}

  /// Default for conformers that hold no session: the credential can never be reported, so the
  /// listener is not retained and the shared spent handle is returned — the same contract
  /// `Portal` follows for a Client API Key.
  @discardableResult
  func onSessionInvalidated(_: @escaping @MainActor () -> Void) -> PortalSessionInvalidationHandle {
    .spent
  }

  /// Default for conformers that only implement `backupWallet` (wrappers and test doubles): the
  /// same backup, without the backup share pair ids, which only `Portal` knows.
  ///
  /// The result's `backupSharePairIds` is always empty, so an app that stores the cipher text
  /// under every backup share pair id stores nothing. A wrapper used for Self-Managed Backups
  /// must forward this method to `Portal` instead of relying on this default.
  func backupWalletWithResult(
    _ method: BackupMethods,
    usingProgressCallback: ((MpcStatus) -> Void)?
  ) async throws -> PortalBackupWalletResult {
    PortalLogger.shared.warn("[PortalProtocol] backupWalletWithResult: this conformer does not implement it, so the result has no backup share pair IDs. Forward it to Portal to get them.")
    let (cipherText, storageCallback) = try await backupWallet(method, usingProgressCallback: usingProgressCallback)
    return PortalBackupWalletResult(cipherText: cipherText, backupSharePairIds: [], storageCallback: storageCallback)
  }
}
