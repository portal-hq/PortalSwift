//
//  ActionFailed.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// An action that failed after it was built. It says what a second try needs: the ID to load the
/// action again, and the transaction that was already sent.
struct ActionFailed: LocalizedError {
  let reason: String
  let message: String
  let actionID: String?
  let transactionID: String?
  let sentHash: String?
  let cause: Error?

  var errorDescription: String? {
    [
      "\(message) (\(reason))",
      cause.map { "Cause: \($0.displayMessage)" },
      actionID.map { "Action: \($0)" },
      transactionID.map { "Transaction: \($0)" },
      sentHash.map { "Already sent: \($0)" }
    ].compactMap { $0 }.joined(separator: ". ")
  }
}
