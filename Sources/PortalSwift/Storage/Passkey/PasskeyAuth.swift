//
//  PasskeyAuth.swift
//  PortalSwift
//
//  Created by Portal Labs, Inc.
//  Copyright © 2022 Portal Labs, Inc. All rights reserved.

import AuthenticationServices
import UIKit

@available(iOS 16.0, *)
public class PasskeyAuth: NSObject, ASAuthorizationControllerPresentationContextProviding, ASAuthorizationControllerDelegate {
  // These need to be sent back to the server as part of the registration and authentication ceremonies
  var assertion: String?
  var attestation: String?

  // Current active UI Window to present passkey modal too
  var authenticationAnchor: ASPresentationAnchor?
  // The caller waiting for the next prompt. `PasskeyStorage` sets it just before it calls
  // `signInWith` or `signUpWith`, which move it into that prompt's entry in `pendingPrompts`.
  var continuation: CheckedContinuation<String, Error>?

  // The domain of our relying party server.
  var domain: String

  /// Builds the controller that runs a prompt's requests. Test seam; defaults to the system's
  /// `ASAuthorizationController`.
  var makeController: ([ASAuthorizationRequest]) -> ASAuthorizationController = { requests in
    ASAuthorizationController(authorizationRequests: requests)
  }

  private let logger = PortalLogger.shared

  /// The prompts that are running, keyed by the controller that runs each one. One entry per
  /// controller means overlapping prompts each resume their own caller, exactly once, from their
  /// own controller's callback, and each prompt is shown in the anchor it started with.
  private var pendingPrompts: [ObjectIdentifier: PendingPrompt] = [:]

  private struct PendingPrompt {
    // Held so the controller outlives its prompt and its identifier can't be reused meanwhile.
    let controller: ASAuthorizationController
    let anchor: ASPresentationAnchor
    let continuation: CheckedContinuation<String, Error>
  }

  deinit {
    self.logger.debug("[PasskeyAuth] PasskeyAuth is being deallocated")
  }

  init(domain: String = "portalhq.io") {
    self.domain = domain
  }

  /// Signs a user up using passkeys to the relying party domain
  /// - Parameters:
  ///   - userName: username harded coded as "Backup"
  ///   - userId: UserId from the 'begin/registration' endpoint
  ///   - challenge: Data object to sign to verify passkey registration
  ///   - anchor: window of current UI
  func signUpWith(_ options: RegistrationOptions) {
    let publicKeyCredentialProvider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: domain)

    let challenge = options.publicKey.challenge.decodeBase64Url()!
    let userId = Data(options.publicKey.user.id.utf8)
    let username = options.publicKey.user.displayName

    let registrationRequest = publicKeyCredentialProvider.createCredentialRegistrationRequest(challenge: challenge, name: username, userID: userId)

    if let attestation = options.publicKey.attestation {
      registrationRequest.attestationPreference = ASAuthorizationPublicKeyCredentialAttestationKind(rawValue: attestation)
    }

    // Check if the webapp requires user verification (see https://docs.hanko.io/guides/userverification)
    if let userVerification = options.publicKey.authenticatorSelection?.userVerification {
      registrationRequest.userVerificationPreference = ASAuthorizationPublicKeyCredentialUserVerificationPreference(rawValue: userVerification)
    }

    // ASAuthorizationSecurityKeyPublicKeyCredentialRegistrationRequests here.
    let authController = self.makeController([registrationRequest])
    self.start(authController, preferImmediatelyAvailableCredentials: false)
  }

  func signInWith(_ options: AuthenticationOptions, preferImmediatelyAvailableCredentials: Bool) {
    let assertionRequest = self.makeAssertionRequest(options)

    // Pass in any mix of supported sign-in request types.
    let authController = self.makeController([assertionRequest])
    self.start(authController, preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials)
  }

  public func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
    guard let authorizationError = error as? ASAuthorizationError else {
      self.logger.error("Unexpected authorization error: \(error.localizedDescription)")
      self.takeContinuation(for: controller)?.resume(throwing: error)
      return
    }

    if authorizationError.code == .canceled {
      // Either the system doesn't find any credentials and the request ends silently, or the user cancels the request.
      // This is a good time to show a traditional login form, or ask the user to create an account.
      self.logger.info("Request canceled.")
      self.takeContinuation(for: controller)?.resume(throwing: authorizationError)
    } else {
      // Another ASAuthorization error.
      // Note: The userInfo dictionary contains useful information.
      self.logger.error("Error: \((error as NSError).userInfo)")
      self.takeContinuation(for: controller)?.resume(throwing: error as NSError)
    }
  }

  public func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    if let anchor = self.pendingPrompts[ObjectIdentifier(controller)]?.anchor {
      return anchor
    }
    // Only reached for a controller this class didn't start: every prompt it starts has an entry.
    if let anchor = self.authenticationAnchor {
      return anchor
    }
    self.logger.error("[PasskeyAuth] No presentation anchor is set for the passkey prompt.")
    return ASPresentationAnchor()
  }

  public func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
    switch authorization.credential {
    case let credentialRegistration as ASAuthorizationPlatformPublicKeyCredentialRegistration:
      self.handleCredentialRegistration(credentialRegistration, from: controller)
    case let credentialAssertion as ASAuthorizationPlatformPublicKeyCredentialAssertion:
      self.handleCredentialAssertion(credentialAssertion, from: controller)
    default:
      self.takeContinuation(for: controller)?.resume(throwing: PasskeyAuthError.ReceivedUnknownAuthorizationType)
    }
  }

  /// Gives `controller` the waiting caller and the current anchor, as a pending prompt.
  ///
  /// Returns `false` when the prompt must not start: when no caller is waiting, or when there is
  /// no anchor, in which case the waiting caller is resumed with
  /// `PasskeyStorageError.noPresentationAnchor`. `PasskeyStorage` checks the anchor before it
  /// gets here; this check covers any other caller of `signInWith`/`signUpWith`.
  func registerPrompt(_ controller: ASAuthorizationController) -> Bool {
    guard let continuation = self.continuation else {
      self.logger.error("[PasskeyAuth] A passkey prompt was requested with no caller waiting for it.")
      return false
    }
    self.continuation = nil

    guard let anchor = self.authenticationAnchor else {
      self.logger.error("[PasskeyAuth] No presentation anchor is set for the passkey prompt.")
      continuation.resume(throwing: PasskeyStorageError.noPresentationAnchor)
      return false
    }

    self.pendingPrompts[ObjectIdentifier(controller)] = PendingPrompt(controller: controller, anchor: anchor, continuation: continuation)
    return true
  }

  // Private functions

  private func start(_ controller: ASAuthorizationController, preferImmediatelyAvailableCredentials: Bool) {
    guard self.registerPrompt(controller) else {
      return
    }
    controller.delegate = self
    controller.presentationContextProvider = self

    if preferImmediatelyAvailableCredentials {
      // If credentials are available, presents a modal sign-in sheet.
      // If there are no locally saved credentials, no UI appears and
      // the system passes ASAuthorizationError.Code.canceled to call
      controller.performRequests(options: .preferImmediatelyAvailableCredentials)
    } else {
      // If credentials are available, presents a modal sign-in sheet.
      // If there are no locally saved credentials, the system presents a QR code to allow signing in with a
      // passkey from a nearby device.
      controller.performRequests()
    }
  }

  /// Removes `controller`'s pending prompt and returns its caller, so that caller is resumed
  /// exactly once even if the controller reports the prompt's end twice.
  private func takeContinuation(for controller: ASAuthorizationController) -> CheckedContinuation<String, Error>? {
    guard let prompt = self.pendingPrompts.removeValue(forKey: ObjectIdentifier(controller)) else {
      self.logger.warn("[PasskeyAuth] A passkey result arrived with no caller waiting for it.")
      return nil
    }
    return prompt.continuation
  }

  private func handleCredentialAssertion(_ assertion: ASAuthorizationPlatformPublicKeyCredentialAssertion, from controller: ASAuthorizationController) {
    self.logger.info("A passkey was used to sign in")

    guard let signature = assertion.signature else {
      self.takeContinuation(for: controller)?.resume(throwing: PasskeyAuthError.MissingSignature)
      return
    }
    guard let authenticatorData = assertion.rawAuthenticatorData else {
      self.takeContinuation(for: controller)?.resume(throwing: PasskeyAuthError.MissingAuthenticatorData)
      return
    }
    guard let userID = assertion.userID else {
      self.takeContinuation(for: controller)?.resume(throwing: PasskeyAuthError.MissingAuthenticatorData)
      return
    }
    let clientDataJSON = assertion.rawClientDataJSON
    let credentialId = assertion.credentialID

    let payload = ["rawId": credentialId.toBase64Url(),
                   "id": credentialId.toBase64Url(),
                   "clientExtensionResults": [String: Any](),
                   "type": "public-key",
                   "response": [
                     "clientDataJSON": clientDataJSON.toBase64Url(),
                     "authenticatorData": authenticatorData.toBase64Url(),
                     "signature": signature.toBase64Url(),
                     "userHandle": String(data: userID, encoding: .utf8)
                   ]] as [String: Any]

    guard let payloadJSONData = try? JSONSerialization.data(withJSONObject: payload, options: .fragmentsAllowed),
          let payloadJSONText = String(data: payloadJSONData, encoding: .utf8)
    else {
      self.takeContinuation(for: controller)?.resume(throwing: PasskeyAuthError.UnableToEncodeCredential)
      return
    }
    self.assertion = payloadJSONText
    self.takeContinuation(for: controller)?.resume(returning: payloadJSONText)
  }

  private func handleCredentialRegistration(_ registration: ASAuthorizationPlatformPublicKeyCredentialRegistration, from controller: ASAuthorizationController) {
    self.logger.info("A new passkey was registered")

    guard let attestationObject = registration.rawAttestationObject else {
      self.takeContinuation(for: controller)?.resume(throwing: PasskeyAuthError.MissingAttestationObject)
      return
    }
    let clientDataJSON = registration.rawClientDataJSON
    let credentialID = registration.credentialID

    // Build the attestaion object
    let payload = ["rawId": credentialID.toBase64Url(),
                   "id": credentialID.toBase64Url(),
                   "clientExtensionResults": [String: Any](),
                   "type": "public-key",
                   "response": [
                     "attestationObject": attestationObject.toBase64Url(),
                     "clientDataJSON": clientDataJSON.toBase64Url()
                   ]] as [String: Any]

    guard let payloadJSONData = try? JSONSerialization.data(withJSONObject: payload, options: .fragmentsAllowed),
          let payloadJSONText = String(data: payloadJSONData, encoding: .utf8)
    else {
      self.takeContinuation(for: controller)?.resume(throwing: PasskeyAuthError.UnableToEncodeCredential)
      return
    }
    self.attestation = payloadJSONText
    self.takeContinuation(for: controller)?.resume(returning: payloadJSONText)
  }

  private func base64URLEncode(_ data: Data) -> String {
    let base64 = data.base64EncodedString()
    let base64URL = base64
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
    return base64URL
  }
}

@available(iOS 16.0, *)
extension PasskeyAuth {
  /// Builds the sign-in request for `options`. It allows only the passkeys the server lists in
  /// `allowCredentials`, so the system doesn't offer other passkeys the device has for the domain,
  /// which the server would reject. IDs that are missing or can't be decoded are skipped. With no
  /// usable ID it allows any passkey for the domain, as before. Both cases log a warning.
  func makeAssertionRequest(_ options: AuthenticationOptions) -> ASAuthorizationPlatformPublicKeyCredentialAssertionRequest {
    let publicKeyCredentialProvider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: domain)
    let challenge = options.publicKey.challenge.decodeBase64Url()!

    let assertionRequest = publicKeyCredentialProvider.createCredentialAssertionRequest(challenge: challenge)

    let listed = options.publicKey.allowCredentials
    let credentialIds = listed
      .compactMap { $0.id?.decodeBase64Url() }
      .filter { !$0.isEmpty }

    if credentialIds.isEmpty {
      let reason = listed.isEmpty ? "The server listed no passkeys" : "None of the \(listed.count) passkey IDs the server listed is usable"
      self.logger.warn("[PasskeyAuth] \(reason), so the system may offer any passkey for \(self.domain).")
      return assertionRequest
    }

    if credentialIds.count < listed.count {
      self.logger.warn("[PasskeyAuth] Skipped \(listed.count - credentialIds.count) of the \(listed.count) passkey IDs the server listed because they are missing or can't be decoded.")
    }
    assertionRequest.allowedCredentials = credentialIds.map {
      ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0)
    }
    return assertionRequest
  }
}

extension String {
  func decodeBase64Url() -> Data? {
    var base64 = self
      .replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    if base64.count % 4 != 0 {
      base64.append(String(repeating: "=", count: 4 - base64.count % 4))
    }
    return Data(base64Encoded: base64)
  }
}

extension Data {
  func toBase64Url() -> String {
    return self.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
}

public typealias AuthorizationCompletion = (_ result: Result<String>) -> Void

public typealias RegistrationCompletion = (_ result: Result<String>) -> Void

public enum PasskeyAuthError: LocalizedError {
  case MissingSignature
  case MissingAuthenticatorData
  case MissingUserID
  case ReceivedUnknownAuthorizationType
  /// The new passkey came back without an attestation object.
  case MissingAttestationObject
  /// The passkey response could not be encoded as JSON for the server.
  case UnableToEncodeCredential
}
