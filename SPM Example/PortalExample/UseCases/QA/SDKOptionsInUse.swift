//
//  SDKOptionsInUse.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Proves that the SDK options took effect. Everything works with and without them, so only the SDK's
/// own log lines show which way it went. The backup journeys run this after they have signed.
struct SDKOptionsInUse: UseCase {
  let id = "qa.sdkOptions"
  let options: () async -> AppOptions
  /// What the SDK has logged since its `Portal` was created, because that is when it reads its options.
  let lines: () async -> [String]

  func run(_: RunContext) async throws -> UseCaseOutput {
    let options = await options()
    guard options.logLevel == .debug else { throw DebugLinesAreOff() }
    let lines = await lines()

    func isOn(whenLogged on: String, notWhenLogged off: String, _ name: String) throws -> Bool {
      if lines.contains(where: { $0.contains(on) }) { return true }
      if lines.contains(where: { $0.contains(off) }) { return false }
      throw NoDataToCheck(path: name)
    }
    let presignatures = try isOn(whenLogged: "Signing with presignature", notWhenLogged: "Using normal sign", "presignatures")
    let preGenerated = try isOn(whenLogged: "using the API MPC Enclave flow", notWhenLogged: "using the binary MPC flow", "preGeneratedWallet")
    // The SDK has no line for "off". The lines above show that it signed, so without this one it was off.
    let enclave = lines.contains { $0.contains("Signing with the Enclave MPC API") }
    return UseCaseOutput(
      Report(presignatures: presignatures, preGeneratedWallet: preGenerated, enclave: enclave),
      extraChecks: [
        check("Presignatures", presignatures, wanted: options.usePresignatures),
        check("Pre-generated wallet", preGenerated, wanted: options.usePreGeneratedWallet),
        check("Enclave MPC", enclave, wanted: options.useEnclave)
      ]
    )
  }

  private func check(_ name: String, _ isOn: Bool, wanted: Bool) -> CheckResult {
    CheckResult(name: "\(name): \(wanted ? "on" : "off")", passed: isOn == wanted, detail: "The SDK's log says \(isOn ? "on" : "off")")
  }

  private struct Report {
    let presignatures: Bool
    let preGeneratedWallet: Bool
    let enclave: Bool
  }
}

struct DebugLinesAreOff: LocalizedError {
  var errorDescription: String? { "Set the SDK log level to Debug in Settings, then create a wallet and sign" }
}
