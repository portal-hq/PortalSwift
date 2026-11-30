//
//  PortalProviderSpy.swift
//
//
//  Created by Ahmed Ragab on 23/08/2024.
//

import AnyCodable
import Foundation
@testable import PortalSwift

class PortalProviderSpy: PortalProviderProtocol {
  var chainId: Int?
  var address: String?
  var api: PortalApiProtocol?

  /// The concrete provider the chainable spy methods hand back.
  ///
  /// It is stored non-optionally: the credentials layer now rejects a blank Client API Key, so the
  /// old implicitly-unwrapped optional (built with `apiKey: ""`) became `nil` and trapped — killing
  /// the whole `xctest` process — the first time a test called `emit`/`on`/`once`.
  let mockPortalProvider: PortalProvider

  /// - Parameter credentials: The credential the returned provider is built with. Defaults to
  ///   `MockConstants.mockCredentials` so the credentials layer accepts it.
  init(credentials: PortalCredentials = MockConstants.mockCredentials) throws {
    self.mockPortalProvider = try PortalProvider(
      credentials: credentials,
      rpcConfig: [:],
      keychain: PortalKeychain(),
      autoApprove: true
    )
  }

  // Tracking variables for `emit` function
  private(set) var emitCallsCount = 0
  private(set) var emitEventParam: Events.RawValue?
  private(set) var emitDataParam: Any?

  func emit(event: Events.RawValue, data: Any) -> PortalProvider {
    emitCallsCount += 1
    emitEventParam = event
    emitDataParam = data
    return mockPortalProvider
  }

  // Tracking variables for `on` function
  private(set) var onCallsCount = 0
  private(set) var onEventParam: Events.RawValue?
  private(set) var onCallbackParam: ((_ data: Any) -> Void)?

  func on(event: Events.RawValue, callback: @escaping (_ data: Any) -> Void) -> PortalProvider {
    onCallsCount += 1
    onEventParam = event
    onCallbackParam = callback
    return mockPortalProvider
  }

  // Tracking variables for `once` function
  private(set) var onceCallsCount = 0
  private(set) var onceEventParam: Events.RawValue?
  private(set) var onceCallbackParam: ((_ data: Any) throws -> Void)?

  func once(event: Events.RawValue, callback: @escaping (_ data: Any) throws -> Void) -> PortalProvider {
    onceCallsCount += 1
    onceEventParam = event
    onceCallbackParam = callback
    return mockPortalProvider
  }

  // Tracking variables for `removeListener` function
  private(set) var removeListenerCallsCount = 0
  private(set) var removeListenerEventParam: Events.RawValue?

  func removeListener(event: Events.RawValue) -> PortalProvider {
    removeListenerCallsCount += 1
    removeListenerEventParam = event
    return mockPortalProvider
  }

  // Tracking variables for the async `request` function with RequestOptions
  private(set) var requestOptionsCallsCount = 0
  private(set) var requestOptionsChainIdParam: String?
  private(set) var requestOptionsMethodParam: PortalRequestMethod?
  private(set) var requestOptionsParamsParam: [AnyCodable]?
  private(set) var requestOptionsOptionsParam: RequestOptions?
  /// Every call, in order.
  private(set) var requestOptionsHistory: [(chainId: String, method: PortalRequestMethod, params: [AnyCodable]?, options: RequestOptions?)] = []
  /// The `result` returned per method; `""` for a method not listed.
  var requestOptionsReturnValues: [PortalRequestMethod: Any] = [:]
  /// Thrown by every call when set.
  var requestOptionsError: Error?

  func request(chainId: String, method: PortalRequestMethod, params: [AnyCodable]?, options: RequestOptions?) async throws -> PortalProviderResult {
    requestOptionsCallsCount += 1
    requestOptionsChainIdParam = chainId
    requestOptionsMethodParam = method
    requestOptionsParamsParam = params
    requestOptionsOptionsParam = options
    requestOptionsHistory.append((chainId, method, params, options))
    if let requestOptionsError {
      throw requestOptionsError
    }
    return PortalProviderResult(id: "", result: requestOptionsReturnValues[method] ?? "")
  }

  // Tracking variables for the async `request` function with PortalRequestMethod
  private(set) var requestAsyncMethodCallsCount = 0
  private(set) var requestAsyncMethodChainIdParam: String?
  private(set) var requestAsyncMethodMethodParam: PortalRequestMethod?
  private(set) var requestAsyncMethodParamsParam: [AnyCodable]?
  private(set) var requestAsyncMethodSignatureApprovalMemoParam: String?

  func request(_ chainId: String, withMethod: PortalRequestMethod, andParams: [AnyCodable]?, signatureApprovalMemo: String?) async throws -> PortalProviderResult {
    requestAsyncMethodCallsCount += 1
    requestAsyncMethodChainIdParam = chainId
    requestAsyncMethodMethodParam = withMethod
    requestAsyncMethodParamsParam = andParams
    requestAsyncMethodSignatureApprovalMemoParam = signatureApprovalMemo
    return PortalProviderResult(id: "", result: "")
  }

  // Tracking variables for the async `request` function with String method
  private(set) var requestAsyncStringCallsCount = 0
  private(set) var requestAsyncStringChainIdParam: String?
  private(set) var requestAsyncStringMethodParam: String?
  private(set) var requestAsyncStringParamsParam: [AnyCodable]?
  private(set) var requestAsyncStringSignatureApprovalMemoParam: String?

  func request(_ chainId: String, withMethod: String, andParams: [AnyCodable]?, signatureApprovalMemo: String?) async throws -> PortalProviderResult {
    requestAsyncStringCallsCount += 1
    requestAsyncStringChainIdParam = chainId
    requestAsyncStringMethodParam = withMethod
    requestAsyncStringParamsParam = andParams
    requestAsyncStringSignatureApprovalMemoParam = signatureApprovalMemo
    return PortalProviderResult(id: "", result: "")
  }

  // Tracking variables for `request` function with ETHRequestPayload
  private(set) var requestPayloadCompletionCallsCount = 0
  private(set) var requestPayloadCompletionPayloadParam: ETHRequestPayload?
  private(set) var requestPayloadCompletionCompletionParam: ((Result<RequestCompletionResult>) -> Void)?

  func request(payload: ETHRequestPayload, completion: @escaping (Result<RequestCompletionResult>) -> Void) {
    requestPayloadCompletionCallsCount += 1
    requestPayloadCompletionPayloadParam = payload
    requestPayloadCompletionCompletionParam = completion
  }

  // Tracking variables for `request` function with ETHTransactionPayload
  private(set) var requestTransactionCompletionCallsCount = 0
  private(set) var requestTransactionCompletionPayloadParam: ETHTransactionPayload?
  private(set) var requestTransactionCompletionCompletionParam: ((Result<TransactionCompletionResult>) -> Void)?

  func request(payload: ETHTransactionPayload, completion: @escaping (Result<TransactionCompletionResult>) -> Void) {
    requestTransactionCompletionCallsCount += 1
    requestTransactionCompletionPayloadParam = payload
    requestTransactionCompletionCompletionParam = completion
  }

  // Tracking variables for `request` function with ETHAddressPayload
  private(set) var requestAddressCompletionCallsCount = 0
  private(set) var requestAddressCompletionPayloadParam: ETHAddressPayload?
  private(set) var requestAddressCompletionCompletionParam: ((Result<AddressCompletionResult>) -> Void)?

  func request(payload: ETHAddressPayload, completion: @escaping (Result<AddressCompletionResult>) -> Void) {
    requestAddressCompletionCallsCount += 1
    requestAddressCompletionPayloadParam = payload
    requestAddressCompletionCompletionParam = completion
  }

  // Tracking variables for `setChainId` function
  private(set) var setChainIdCallsCount = 0
  private(set) var setChainIdValueParam: Int?

  func setChainId(value: Int) throws -> PortalProvider {
    setChainIdCallsCount += 1
    setChainIdValueParam = value
    return mockPortalProvider
  }

  private(set) var getRpcUrlCallsCount = 0
  private(set) var getRpcUrlChainIdParam: String?

  /// Thrown by `getRpcUrl` when set, as for a chain with no RPC endpoint configured.
  var getRpcUrlError: Error?

  func getRpcUrl(_ chainId: String) throws -> String {
    getRpcUrlCallsCount += 1
    getRpcUrlChainIdParam = chainId
    if let getRpcUrlError {
      throw getRpcUrlError
    }
    return ""
  }

  private(set) var updateChainCount = 0
  private(set) var updateChainNewChainIdParam: String?

  func updateChain(newChainId: String) {
    updateChainCount += 1
    updateChainNewChainIdParam = newChainId
  }
}
