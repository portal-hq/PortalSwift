//
//  SignTransaction.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

struct SignTransaction: UseCase {
  let id = "signing.signTransaction"
  let signing: SigningCalls

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    let recipient = try run.input("to")
    let signed = try await signing.signTransaction(to: recipient, value: run.input("value"), chainID: run.input("network"))
    // The recipient is inside the signed bytes, without `0x`.
    let isForRecipient = signed.lowercased().contains(recipient.lowercased().dropFirst(2))
    return UseCaseOutput(
      ["signedTransaction": signed, "to": recipient],
      extraChecks: [CheckResult(name: "It pays the recipient", passed: isForRecipient, detail: isForRecipient ? "" : "\(recipient) isn't in it")]
    )
  }
}
