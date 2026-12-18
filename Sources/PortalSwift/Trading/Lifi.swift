//
//  Lifi.swift
//  PortalSwift
//
//  Created by Ahmed Ragab on 23/11/2025.
//

import Foundation

/// Protocol defining the interface for Lifi trading provider functionality.
public protocol LifiProtocol {
  func getRoutes(request: LifiRoutesRequest) async throws -> LifiRoutesResponse
  func getQuote(request: LifiQuoteRequest) async throws -> LifiQuoteResponse
  func getStatus(request: LifiStatusRequest) async throws -> LifiStatusResponse
  func getRouteStep(request: LifiStepTransactionRequest) async throws -> LifiStepTransactionResponse
  func tradeAsset(params: LifiTradeAssetParams) async throws -> LifiTradeAssetResult
  func pollStatus(
    request: LifiStatusRequest,
    onUpdate: ((LifiStatusRawResponse) -> Bool)?,
    options: LifiPollStatusOptions
  ) async throws -> LifiStatusRawResponse
}

public extension LifiProtocol {
  /// Convenience overload that polls with default options and no update callback.
  func pollStatus(request: LifiStatusRequest) async throws -> LifiStatusRawResponse {
    return try await pollStatus(request: request, onUpdate: nil, options: LifiPollStatusOptions())
  }

  /// Convenience overload that polls with custom options and no update callback.
  func pollStatus(request: LifiStatusRequest, options: LifiPollStatusOptions) async throws -> LifiStatusRawResponse {
    return try await pollStatus(request: request, onUpdate: nil, options: options)
  }

  /// Convenience overload that polls with an update callback and default options.
  func pollStatus(
    request: LifiStatusRequest,
    onUpdate: @escaping (LifiStatusRawResponse) -> Bool
  ) async throws -> LifiStatusRawResponse {
    return try await pollStatus(request: request, onUpdate: onUpdate, options: LifiPollStatusOptions())
  }
}

/// Lifi provider implementation for trading functionality.
public class Lifi: LifiProtocol {
  /// The smallest interval, in milliseconds, allowed between status polls (guards against busy-waiting).
  private static let minPollIntervalMs = 100

  /// The largest millisecond value that can be converted to nanoseconds without overflowing `UInt64`.
  private static let maxSleepMs = Int(UInt64.max / 1_000_000)

  /// The largest integer a `Double` can represent exactly (2^53); beyond this, integer values can
  /// be silently rounded, so a numeric `value` above it must be provided as a string instead.
  private static let maxSafeIntegerDouble = Double(9_007_199_254_740_992)

  /// Converts a millisecond duration into nanoseconds for `Task.sleep`, clamping to a non-negative
  /// value that can't overflow `UInt64` when multiplied by 1_000_000.
  private static func sleepNanoseconds(fromMs ms: Int) -> UInt64 {
    return UInt64(min(max(0, ms), maxSleepMs)) * 1_000_000
  }

  private let api: PortalLifiTradingApiProtocol
  private let signAndSendTransaction: LifiSignAndSendTransaction?
  private let waitForConfirmation: LifiWaitForConfirmation?
  private let stepPollOptions: LifiPollStatusOptions
  private let logger = PortalLogger.shared

  /// Create an instance of Lifi.
  /// - Parameters:
  ///   - api: The PortalLifiTradingApi instance to use for trading operations.
  ///   - signAndSendTransaction: Closure that signs and submits an EVM transaction (injected by Portal).
  ///   - waitForConfirmation: Closure that waits for on-chain confirmation (injected by Portal).
  ///   - stepPollOptions: Polling configuration used per-step while executing `tradeAsset`.
  public init(
    api: PortalLifiTradingApiProtocol,
    signAndSendTransaction: LifiSignAndSendTransaction? = nil,
    waitForConfirmation: LifiWaitForConfirmation? = nil,
    stepPollOptions: LifiPollStatusOptions = LifiPollStatusOptions(everyMs: 10_000, initialDelayMs: 0, timeoutMs: 600_000)
  ) {
    self.api = api
    self.signAndSendTransaction = signAndSendTransaction
    self.waitForConfirmation = waitForConfirmation
    self.stepPollOptions = stepPollOptions
  }

  /// Retrieves routes from the Lifi integration.
  public func getRoutes(request: LifiRoutesRequest) async throws -> LifiRoutesResponse {
    return try await api.getRoutes(request: request)
  }

  /// Retrieves a quote from the Lifi integration.
  public func getQuote(request: LifiQuoteRequest) async throws -> LifiQuoteResponse {
    return try await api.getQuote(request: request)
  }

  /// Retrieves the status of a transaction from the Lifi integration.
  public func getStatus(request: LifiStatusRequest) async throws -> LifiStatusResponse {
    return try await api.getStatus(request: request)
  }

  /// Retrieves an unsigned transaction from the Lifi integration that has yet to be signed/submitted.
  public func getRouteStep(request: LifiStepTransactionRequest) async throws -> LifiStepTransactionResponse {
    return try await api.getRouteStep(request: request)
  }

  /// High-level bridging method that fetches routes, executes each step sequentially
  /// (sign, confirm on-chain, poll LiFi status until terminal), and returns the resulting
  /// transaction hashes, executed steps, and the selected route.
  /// - Parameter params: The parameters describing the desired trade.
  /// - Returns: A `LifiTradeAssetResult` containing the executed transaction hashes, steps, and route.
  public func tradeAsset(params: LifiTradeAssetParams) async throws -> LifiTradeAssetResult {
    let report: (LifiTradeAssetProgressStatus, LifiTradeAssetProgressData) -> Void = { status, data in
      params.onProgress?(status, data)
    }

    do {
      return try await executeTradeAsset(params: params, report: report)
    } catch is CancellationError {
      // A cancelled trade is not a failure; propagate without reporting `.failed`.
      throw CancellationError()
    } catch {
      let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
      report(.failed, LifiTradeAssetProgressData(errorMessage: message))
      throw error
    }
  }

  /// Polls the LiFi status for a transfer until it reaches DONE (or `onUpdate` returns `false`).
  /// - Parameters:
  ///   - request: The status request describing which transfer to poll.
  ///   - onUpdate: Optional callback invoked on each non-terminal status. Return `false` to stop polling.
  ///   - options: Polling configuration (interval, initial delay, timeout).
  /// - Returns: The `LifiStatusRawResponse` for a DONE transfer, or the most recent non-terminal
  ///   status if `onUpdate` returned `false` to stop polling early.
  /// - Throws: `LifiTradeAssetError.lifiTransferFailed` if the transfer reaches a FAILED terminal
  ///   state, or `LifiTradeAssetError.pollTimeout` if the timeout elapses first. A
  ///   `PortalCredentialError` (the session is gone) or `PortalRequestsError.unauthorized` (the
  ///   backend rejected the credential) is rethrown on the tick it occurs rather than retried
  ///   until the timeout: nothing about waiting would change the answer.
  public func pollStatus(
    request: LifiStatusRequest,
    onUpdate: ((LifiStatusRawResponse) -> Bool)?,
    options: LifiPollStatusOptions
  ) async throws -> LifiStatusRawResponse {
    return try await pollStatusUntilTerminal(request: request, options: options, onUpdate: onUpdate)
  }

  /*******************************************
   * Private functions
   *******************************************/

  private func executeTradeAsset(
    params: LifiTradeAssetParams,
    report: @escaping (LifiTradeAssetProgressStatus, LifiTradeAssetProgressData) -> Void
  ) async throws -> LifiTradeAssetResult {
    guard let signAndSend = signAndSendTransaction else {
      throw LifiTradeAssetError.missingSigner
    }
    guard let waitForConfirmation = waitForConfirmation else {
      throw LifiTradeAssetError.missingConfirmation
    }

    report(.fetchingRoutes, LifiTradeAssetProgressData())

    let routesRequest = LifiRoutesRequest(
      fromChainId: params.fromChain,
      fromAmount: params.amount,
      fromTokenAddress: params.fromToken,
      toChainId: params.toChain,
      toTokenAddress: params.toToken,
      fromAddress: params.fromAddress,
      // Honor the documented behavior: when no recipient is provided, fall back to the sender.
      toAddress: params.toAddress ?? params.fromAddress
    )

    let routesResponse = try await api.getRoutes(request: routesRequest)
    guard let routes = routesResponse.data?.rawResponse.routes, !routes.isEmpty else {
      if routesResponse.data == nil, let error = routesResponse.error, !error.isEmpty {
        throw LifiTradeAssetError.apiError(error)
      }
      throw LifiTradeAssetError.noRoutesFound
    }

    let routeIndex = params.routeIndex ?? 0
    guard routeIndex >= 0, routeIndex < routes.count else {
      throw LifiTradeAssetError.routeIndexOutOfBounds
    }

    let route = routes[routeIndex]
    guard !route.steps.isEmpty else {
      throw LifiTradeAssetError.routeHasNoSteps
    }

    let totalSteps = route.steps.count
    report(.routeSelected, LifiTradeAssetProgressData(routeIndex: routeIndex, totalSteps: totalSteps, route: route))

    var hashes: [String] = []
    var executedSteps: [LifiStep] = []

    for (stepIndex, step) in route.steps.enumerated() {
      report(.preparingStep, LifiTradeAssetProgressData(routeIndex: routeIndex, stepIndex: stepIndex, totalSteps: totalSteps, route: route, step: step))

      let stepResponse = try await api.getRouteStep(request: step)
      guard let rawStep = stepResponse.data?.rawResponse else {
        if let error = stepResponse.error, !error.isEmpty {
          throw LifiTradeAssetError.apiError(error)
        }
        throw LifiTradeAssetError.missingTransactionRequest
      }
      executedSteps.append(rawStep)

      guard let transactionRequest = rawStep.transactionRequest else {
        // No transaction request at all on the step.
        throw LifiTradeAssetError.missingTransactionRequest
      }
      guard let txParams = transactionRequest.value as? [String: Any] else {
        // Present, but not the expected object shape — malformed rather than missing.
        throw LifiTradeAssetError.invalidTransactionRequest
      }

      let ethTransaction = try parseLifiTransactionRequest(txParams)
      let network = resolveStepNetworkCaip2(step: rawStep, txParams: txParams)

      report(.signing, LifiTradeAssetProgressData(routeIndex: routeIndex, stepIndex: stepIndex, totalSteps: totalSteps, route: route, step: rawStep))

      let txHash = try await signAndSend(ethTransaction, network)
      hashes.append(txHash)

      report(.submitted, LifiTradeAssetProgressData(routeIndex: routeIndex, stepIndex: stepIndex, totalSteps: totalSteps, route: route, step: rawStep, txHash: txHash))
      report(.confirming, LifiTradeAssetProgressData(routeIndex: routeIndex, stepIndex: stepIndex, totalSteps: totalSteps, route: route, step: rawStep, txHash: txHash))

      let confirmation = try await waitForConfirmation(txHash, network)
      switch confirmation {
      case .confirmed:
        break
      case .reverted:
        throw LifiTradeAssetError.transactionConfirmationFailed(txHash)
      case .timedOut:
        throw LifiTradeAssetError.transactionConfirmationTimedOut(txHash)
      }

      report(.lifiPending, LifiTradeAssetProgressData(routeIndex: routeIndex, stepIndex: stepIndex, totalSteps: totalSteps, route: route, step: rawStep, txHash: txHash))

      let statusRequest = LifiStatusRequest(
        txHash: txHash,
        bridge: statusBridgeFromTool(rawStep.tool),
        fromChain: rawStep.action.fromChainId,
        toChain: rawStep.action.toChainId
      )

      let terminal = try await pollStatusUntilTerminal(
        request: statusRequest,
        options: stepPollOptions,
        onUpdate: { raw in
          report(.lifiPending, LifiTradeAssetProgressData(routeIndex: routeIndex, stepIndex: stepIndex, totalSteps: totalSteps, route: route, step: rawStep, txHash: txHash, lifiStatus: raw))
          return true
        }
      )

      report(.stepDone, LifiTradeAssetProgressData(routeIndex: routeIndex, stepIndex: stepIndex, totalSteps: totalSteps, route: route, step: rawStep, txHash: txHash, lifiStatus: terminal))
    }

    report(.complete, LifiTradeAssetProgressData(routeIndex: routeIndex, totalSteps: totalSteps, route: route))

    return LifiTradeAssetResult(hashes: hashes, steps: executedSteps, route: route)
  }

  private func pollStatusUntilTerminal(
    request: LifiStatusRequest,
    options: LifiPollStatusOptions,
    onUpdate: ((LifiStatusRawResponse) -> Bool)?
  ) async throws -> LifiStatusRawResponse {
    let startTime = Date()

    // Clamp interval/delay/timeout so the UInt64 conversions below can't trap on negatives, a
    // zero/negative `everyMs` can't turn the loop into a busy-wait, and a negative `timeoutMs`
    // can't force an instant timeout.
    let initialDelayMs = max(0, options.initialDelayMs)
    let pollIntervalMs = max(Self.minPollIntervalMs, options.everyMs)
    let timeoutMs = max(0, options.timeoutMs)

    if initialDelayMs > 0 {
      // Use `try` (not `try?`) so task cancellation propagates during the initial delay.
      try await Task.sleep(nanoseconds: Self.sleepNanoseconds(fromMs: initialDelayMs))
    }

    while true {
      try Task.checkCancellation()

      let elapsedMs = Int(Date().timeIntervalSince(startTime) * 1000.0)
      if elapsedMs >= timeoutMs {
        throw LifiTradeAssetError.pollTimeout
      }

      do {
        let response = try await api.getStatus(request: request)
        if let raw = response.data?.rawResponse {
          switch raw.status {
          case .done:
            return raw
          case .failed:
            let detail = raw.substatusMessage ?? raw.substatus?.rawValue ?? "LiFi transfer FAILED"
            throw LifiTradeAssetError.lifiTransferFailed(detail)
          default:
            if let onUpdate = onUpdate {
              let carryOn = onUpdate(raw)
              if !carryOn {
                return raw
              }
            }
          }
        } else {
          // No status payload — log the API-level error (if any) so a persistent failure isn't
          // surfaced as an opaque pollTimeout with no diagnostic signal, then keep polling.
          logger.warn("Lifi.pollStatus() - getStatus returned no data, will retry: \(response.error ?? "unknown error")")
        }
      } catch let error as LifiTradeAssetError {
        // Terminal/programmer errors should propagate; transient network errors are retried below.
        throw error
      } catch is CancellationError {
        // Cancellation must stop polling immediately rather than being treated as transient.
        throw CancellationError()
      } catch let error as PortalCredentialError {
        // The session is gone (invalidated by a 401 elsewhere, or a host sign-out). Every further
        // tick would throw the same before touching the network; surface it now rather than
        // reporting a timed-out transfer ten minutes later.
        logger.error("Lifi.pollStatus() - Credential unavailable (\(error.reason?.rawValue ?? "INVALID_API_KEY")); stopping the status poll.")
        throw error
      } catch PortalRequestsError.unauthorized {
        logger.error("Lifi.pollStatus() - The backend rejected the credential; stopping the status poll.")
        throw PortalRequestsError.unauthorized
      } catch {
        logger.warn("Lifi.pollStatus() - transient error, will retry: \(error.localizedDescription)")
      }

      // Sleep until the next poll, but never past the remaining timeout so the overall deadline
      // is honored (rather than overshooting by up to one interval). Recompute elapsed AFTER the
      // status call so time spent awaiting the network is counted. Use `try` (not `try?`) so task
      // cancellation propagates between polls.
      let elapsedAfterStatusMs = Int(Date().timeIntervalSince(startTime) * 1000.0)
      let remainingMs = max(0, timeoutMs - elapsedAfterStatusMs)
      try await Task.sleep(nanoseconds: Self.sleepNanoseconds(fromMs: min(pollIntervalMs, remainingMs)))
    }
  }

  /// Parses a LiFi step's `transactionRequest` dictionary into an `ETHTransactionParam`.
  private func parseLifiTransactionRequest(_ txParams: [String: Any]) throws -> ETHTransactionParam {
    guard let from = txParams["from"] as? String,
          let to = txParams["to"] as? String
    else {
      throw LifiTradeAssetError.invalidTransactionRequest
    }

    // Default to no value when the key is absent (native no-value txs). When it IS present, fail
    // fast on anything invalid rather than silently signing "0x0" (a wrong amount).
    var value = "0x0"
    if let rawValue = txParams["value"] {
      if let valueString = rawValue as? String {
        value = valueString
      } else if let valueInt = rawValue as? Int {
        guard valueInt >= 0 else {
          throw LifiTradeAssetError.invalidTransactionRequest
        }
        // Use %llx (64-bit) so large wei amounts are not truncated like %x (32-bit) would.
        value = String(format: "0x%llx", UInt64(valueInt))
      } else if let valueDouble = rawValue as? Double {
        // Some decoders surface JSON numbers as Double. EVM `value` is an integer wei amount, so
        // reject fractional values and anything outside the IEEE-754 safe-integer range (±2^53) —
        // beyond that a Double can't represent every integer, so converting could silently sign a
        // different amount. Such values must be provided as a string instead.
        guard valueDouble >= 0,
              valueDouble <= Self.maxSafeIntegerDouble,
              valueDouble.rounded(.towardZero) == valueDouble
        else {
          throw LifiTradeAssetError.invalidTransactionRequest
        }
        value = String(format: "0x%llx", UInt64(valueDouble))
      } else {
        // Present but an unexpected type — malformed, don't silently fall back to "0x0".
        throw LifiTradeAssetError.invalidTransactionRequest
      }
    }

    let data = txParams["data"] as? String ?? "0x"

    var ethTransaction = ETHTransactionParam(from: from, to: to, value: value, data: data)

    // Map gasLimit -> gas; leave nonce nil so multi-step trades get a fresh nonce per step.
    if let gasLimit = txParams["gasLimit"] as? String {
      ethTransaction.gas = gasLimit
    } else if let gas = txParams["gas"] as? String {
      ethTransaction.gas = gas
    }
    if let gasPrice = txParams["gasPrice"] as? String {
      ethTransaction.gasPrice = gasPrice
    }
    if let maxFeePerGas = txParams["maxFeePerGas"] as? String {
      ethTransaction.maxFeePerGas = maxFeePerGas
    }
    if let maxPriorityFeePerGas = txParams["maxPriorityFeePerGas"] as? String {
      ethTransaction.maxPriorityFeePerGas = maxPriorityFeePerGas
    }

    return ethTransaction
  }

  /// Resolves the CAIP-2 network identifier for a step, preferring the transaction request's
  /// chainId and falling back to the step's action.fromChainId.
  private func resolveStepNetworkCaip2(step: LifiStep, txParams: [String: Any]?) -> String {
    var raw: String?
    if let chainIdValue = txParams?["chainId"] {
      if let intValue = chainIdValue as? Int, intValue > 0 {
        raw = String(intValue)
      } else if let stringValue = chainIdValue as? String {
        raw = stringValue
      } else if let doubleValue = chainIdValue as? Double, let intValue = Int(exactly: doubleValue), intValue > 0 {
        // `Int(exactly:)` yields nil for non-integral or out-of-range values (including 2^63);
        // non-positive chain ids are rejected too. Anything invalid falls back to the step's chain.
        raw = String(intValue)
      }
    }
    if raw == nil {
      raw = step.action.fromChainId
    }
    return normalizeToCaip2(raw ?? "")
  }

  /// Normalizes a chain identifier into CAIP-2 form (e.g. "8453" -> "eip155:8453").
  /// Only a positive integer (hex or decimal) is mapped to `eip155:<n>`; already-namespaced values
  /// pass through, and anything unrecognized is returned unchanged rather than emitting a malformed
  /// identifier like `eip155:-1`, `eip155:0x...`, or `eip155:`.
  private func normalizeToCaip2(_ value: String) -> String {
    if value.hasPrefix("eip155:") || value.hasPrefix("solana:") {
      return value
    }
    if value.hasPrefix("0x"), let intValue = Int(value.dropFirst(2), radix: 16), intValue > 0 {
      return "eip155:\(intValue)"
    }
    if let intValue = Int(value), intValue > 0 {
      return "eip155:\(intValue)"
    }
    return value
  }

  /// Maps a LiFi tool string to a `LifiStatusBridge`, if it corresponds to a known bridge.
  private func statusBridgeFromTool(_ tool: String) -> LifiStatusBridge? {
    return LifiStatusBridge(rawValue: tool)
  }
}
