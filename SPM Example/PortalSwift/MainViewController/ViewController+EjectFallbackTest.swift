//
//  ViewController+EjectFallbackTest.swift
//  SPM Example
//
//  Created by Portal Labs, Inc.
//  Copyright © 2026 Portal Labs, Inc. All rights reserved.
//
//  A manual test of the eject fallback with Portal-managed backups. The custodian enables eject
//  once. A first eject attempt fails: the tester dismisses the passkey prompt or enters a wrong
//  password. A second attempt then runs with another backup method, without the custodian
//  enabling eject again.
//
//  - If eject calls `prepare-eject` before it reads the backup, the first attempt has already used
//    up the custodian's eject permission, and the second attempt gets
//    "Wallet is not ejectable. Permission denied."
//  - If eject reads and decrypts the backup first (PortalSwift#735), the second attempt succeeds.
//
//  A successful attempt ejects the wallet, so run this with a test user.
//

import Foundation
import PortalSwift
import UIKit

@available(iOS 16.0, *)
extension ViewController {
  /// The methods a tester can make fail on purpose, for the first attempt.
  private static let ejectFallbackFirstAttemptMethods: [BackupMethods] = [.Passkey, .Password, .PasskeyPrf, .GoogleDrive]

  /// Every method the fallback can use.
  private static let ejectFallbackMethods: [BackupMethods] = [.Passkey, .GoogleDrive, .iCloud, .Password, .PasskeyPrf, .local, .Firebase]

  @IBAction func handleEjectFallbackTest(_: UIButton) {
    Task {
      await self.runEjectFallbackTest()
    }
  }

  private func runEjectFallbackTest() async {
    // Eject needs the custodian: only it can enable eject for a wallet (see `eject()`).
    guard canEjectWallet(resolveCredentialSource(clientAuthSession: ClientAuthCoordinator.shared.session, user: self.user)) else {
      await self.showEjectFallbackAlert(message: "Eject needs the custodian. Sign in with a custodian user, not a Client Auth session.")
      return
    }
    guard let portal, let user, let config else {
      await self.showEjectFallbackAlert(message: "Sign in and create a wallet first.")
      return
    }

    // A fresh client, not the cached one, so the wallets and backups are current.
    let client: ClientResponse
    do {
      client = try await self.runWhileLoading { try await portal.api.getClient() }
    } catch {
      await self.showEjectFallbackAlert(message: "Could not read the client: \(error)")
      return
    }

    guard client.environment?.backupWithPortalEnabled == true else {
      await self.showEjectFallbackAlert(message: "This test needs Portal-managed backups. With self-managed backups the SDK does not call prepare-eject, so a failed attempt uses up nothing.")
      return
    }
    guard let ethereumWallet = client.wallets.first(where: { $0.curve == .SECP256K1 }) else {
      await self.showEjectFallbackAlert(message: "The client has no Ethereum wallet.")
      return
    }
    let solanaWallet = client.wallets.first(where: { $0.curve == .ED25519 })

    let backedUpMethods = Self.ejectFallbackMethods.filter { method in
      ethereumWallet.backupSharePairs.contains { $0.status == .completed && $0.backupMethod == method }
    }
    let firstAttemptMethods = Self.ejectFallbackFirstAttemptMethods.filter(backedUpMethods.contains)
    guard !firstAttemptMethods.isEmpty else {
      await self.showEjectFallbackAlert(message: "Back up the wallet with Passkey, Password, Passkey PRF or Google Drive first.")
      return
    }

    guard let firstMethod = await self.pickEjectFallbackMethod(
      title: "1. First attempt",
      message: "Eject with this method first. You will make this attempt fail.",
      from: firstAttemptMethods
    ) else {
      return
    }
    guard let fallbackMethod = await self.pickEjectFallbackMethod(
      title: "2. Fallback",
      message: "Then eject with this method, without the custodian enabling eject again.",
      from: backedUpMethods
    ) else {
      return
    }

    let wallets = solanaWallet == nil ? "the Ethereum wallet" : "the Ethereum and Solana wallets"
    let started = await self.confirmEjectFallbackTest(message: """
    1. The custodian enables eject once, for \(wallets).
    2. Eject with \(Self.ejectFallbackName(of: firstMethod)). Make it fail: \(Self.ejectFallbackFailureHint(for: firstMethod)).
    3. Eject with \(Self.ejectFallbackName(of: fallbackMethod)), without the custodian enabling eject again.

    If an attempt succeeds, the wallet is ejected. Use a test user.
    """)
    guard started else {
      return
    }

    var report: [String] = []

    // 1. The custodian enables eject, once.
    let walletIds = [ethereumWallet.id] + (solanaWallet.map { [$0.id] } ?? [])
    do {
      try await self.runWhileLoading {
        for walletId in walletIds {
          let ejectableUntil = try await self.enableEjectWithCustodian(walletId: walletId, user: user, config: config)
          self.logger.info("ViewController.runEjectFallbackTest() - Wallet \(walletId) ejectable until \(ejectableUntil)")
        }
      }
      report.append("1. ✅ The custodian enabled eject for \(wallets).")
    } catch {
      report.append("1. ❌ The custodian could not enable eject: \(error)")
      await self.finishEjectFallbackTest(report)
      return
    }

    // 2. The first attempt, which the tester makes fail. With Portal-managed backups the SDK gets the
    // cipher text and the organization shares itself, so none are passed.
    let firstName = Self.ejectFallbackName(of: firstMethod)
    if firstMethod == .Password {
      guard let wrongPassword = await self.askForEjectFallbackPassword(message: "First attempt: enter a wrong password, so this attempt fails.") else {
        report.append("2. Stopped: no password entered. The custodian's permission is still there for \(wallets).")
        await self.finishEjectFallbackTest(report)
        return
      }
      // Stop if the password cannot be set: the attempt would run with an earlier password, which
      // could be the right one, and eject the wallet.
      do {
        try portal.setPassword(wrongPassword)
      } catch {
        report.append("2. Stopped: could not set the password: \(error)")
        await self.finishEjectFallbackTest(report)
        return
      }
    }
    do {
      let privateKeys = try await self.runWhileLoading { try await portal.ejectPrivateKeys(firstMethod, withCipherText: nil, andOrganizationBackupShare: nil, andOrganizationSolanaBackupShare: nil) }
      report.append("2. ⚠️ Eject with \(firstName) succeeded (keys for \(Self.namespaces(of: privateKeys))), so the wallet is ejected and the fallback was not tested. The first attempt has to fail.")
      await self.finishEjectFallbackTest(report)
      return
    } catch {
      report.append("2. ✅ Eject with \(firstName) failed, as planned: \(error)")
    }

    // 3. The fallback, without the custodian enabling eject again.
    let fallbackName = Self.ejectFallbackName(of: fallbackMethod)
    if fallbackMethod == .Password {
      guard let password = await self.askForEjectFallbackPassword(message: "Fallback: enter the correct password.") else {
        report.append("3. Stopped: no password entered.")
        await self.finishEjectFallbackTest(report)
        return
      }
      do {
        try portal.setPassword(password)
      } catch {
        report.append("3. Stopped: could not set the password: \(error)")
        await self.finishEjectFallbackTest(report)
        return
      }
    }
    do {
      let privateKeys = try await self.runWhileLoading { try await portal.ejectPrivateKeys(fallbackMethod, withCipherText: nil, andOrganizationBackupShare: nil, andOrganizationSolanaBackupShare: nil) }
      report.append("3. ✅ Eject with \(fallbackName) succeeded without the custodian enabling eject again (keys for \(Self.namespaces(of: privateKeys))).")
      report.append("Result: the failed attempt did not use up the eject permission. This is the fixed behaviour.")
    } catch {
      let description = "\(error)"
      if description.contains("Permissions expired") {
        report.append("3. ❌ Eject with \(fallbackName) was refused because the eject window ran out: \(description)")
        report.append("Result: inconclusive. The custodian's window (5 minutes by default) expired. Run the test again, faster.")
      } else if description.contains("not ejectable") {
        report.append("3. ❌ Eject with \(fallbackName) was refused: \(description)")
        report.append("Result: reproduced. The failed first attempt used up the custodian's eject permission.")
      } else {
        report.append("3. ❌ Eject with \(fallbackName) failed for another reason: \(description)")
        report.append("Result: inconclusive.")
      }
    }
    await self.finishEjectFallbackTest(report)
  }

  // MARK: - Steps

  /// What the app's eject does before every eject: asks the PortalEx custodian to enable eject for
  /// the wallet. Returns when the permission ends.
  private func enableEjectWithCustodian(walletId: String, user: UserResult, config: ApplicationConfiguration) async throws -> String {
    guard let url = URL(string: "\(config.custodianServerUrl)/mobile/\(user.exchangeUserId)/prepare-eject") else {
      throw URLError(.badURL)
    }
    let request = PortalAPIRequest.custodian(url: url, method: .post, payload: ["walletId": walletId])
    return try await requests.execute(request: request, mappingInResponse: String.self)
  }

  private func finishEjectFallbackTest(_ report: [String]) async {
    for line in report {
      self.logger.info("ViewController.runEjectFallbackTest() - \(line)")
    }
    self.showStatusView(message: report.last ?? "")
    self.updateUIComponents()
    await self.showEjectFallbackAlert(message: report.joined(separator: "\n\n"))
  }

  // MARK: - UI

  private func runWhileLoading<T>(_ operation: () async throws -> T) async rethrows -> T {
    self.startLoading()
    defer { self.stopLoading() }
    return try await operation()
  }

  private func pickEjectFallbackMethod(title: String, message: String, from methods: [BackupMethods]) async -> BackupMethods? {
    await withCheckedContinuation { continuation in
      let sheet = UIAlertController(title: title, message: message, preferredStyle: .actionSheet)
      for method in methods {
        sheet.addAction(UIAlertAction(title: Self.ejectFallbackName(of: method), style: .default) { _ in
          continuation.resume(returning: method)
        })
      }
      sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
        continuation.resume(returning: nil)
      })
      sheet.popoverPresentationController?.sourceView = self.view
      sheet.popoverPresentationController?.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY, width: 0, height: 0)
      self.present(sheet, animated: true)
    }
  }

  private func confirmEjectFallbackTest(message: String) async -> Bool {
    await withCheckedContinuation { continuation in
      let alert = UIAlertController(title: "Eject fallback test", message: message, preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
        continuation.resume(returning: false)
      })
      alert.addAction(UIAlertAction(title: "Start", style: .destructive) { _ in
        continuation.resume(returning: true)
      })
      self.present(alert, animated: true)
    }
  }

  private func askForEjectFallbackPassword(message: String) async -> String? {
    await withCheckedContinuation { continuation in
      let alert = UIAlertController(title: "Password", message: message, preferredStyle: .alert)
      alert.addTextField { textField in
        textField.placeholder = "PASSWORD"
        textField.isSecureTextEntry = true
        textField.keyboardType = .numberPad
      }
      alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
        continuation.resume(returning: nil)
      })
      alert.addAction(UIAlertAction(title: "Submit", style: .default) { _ in
        let password = alert.textFields?.first?.text ?? ""
        continuation.resume(returning: password.isEmpty ? nil : password)
      })
      self.present(alert, animated: true)
    }
  }

  private func showEjectFallbackAlert(message: String) async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      let alert = UIAlertController(title: "Eject fallback test", message: message, preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
        continuation.resume()
      })
      self.present(alert, animated: true)
    }
  }

  // MARK: - Text

  private static func ejectFallbackName(of method: BackupMethods) -> String {
    switch method {
    case .Passkey: return "Passkey"
    case .GoogleDrive: return "Google Drive"
    case .iCloud: return "iCloud"
    case .Password: return "Password"
    case .PasskeyPrf: return "Passkey PRF"
    case .local: return "Local file"
    case .Firebase: return "Firebase"
    default: return method.rawValue
    }
  }

  private static func ejectFallbackFailureHint(for method: BackupMethods) -> String {
    switch method {
    case .Passkey, .PasskeyPrf: return "dismiss the passkey prompt, or run on a device that does not have the passkey"
    case .Password: return "enter a wrong password when asked"
    case .GoogleDrive: return "cancel the Google sign-in when it appears"
    default: return "make the backup read fail"
    }
  }

  private static func namespaces(of privateKeys: [PortalNamespace: String]) -> String {
    privateKeys.keys.map(\.rawValue).sorted().joined(separator: ", ")
  }
}
