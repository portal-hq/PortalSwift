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
  var continuation: CheckedContinuation<String, Error>?

  // The domain of our relying party server.
  var domain: String

  private let logger = PortalLogger.shared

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
    let authController = ASAuthorizationController(authorizationRequests: [registrationRequest])
    authController.delegate = self
    authController.presentationContextProvider = self
    authController.performRequests()
  }

  func signInWith(_ options: AuthenticationOptions, preferImmediatelyAvailableCredentials: Bool) {
    let assertionRequest = self.makeAssertionRequest(options)

    // Pass in any mix of supported sign-in request types.
    let authController = ASAuthorizationController(authorizationRequests: [assertionRequest])
    authController.delegate = self
    authController.presentationContextProvider = self

    if preferImmediatelyAvailableCredentials {
      // If credentials are available, presents a modal sign-in sheet.
      // If there are no locally saved credentials, no UI appears and
      // the system passes ASAuthorizationError.Code.canceled to call
      authController.performRequests(options: .preferImmediatelyAvailableCredentials)
    } else {
      // If credentials are available, presents a modal sign-in sheet.
      // If there are no locally saved credentials, the system presents a QR code to allow signing in with a
      // passkey from a nearby device.
      authController.performRequests()
    }
  }

  public func authorizationController(controller _: ASAuthorizationController, didCompleteWithError error: Error) {
    guard let authorizationError = error as? ASAuthorizationError else {
      self.logger.error("Unexpected authorization error: \(error.localizedDescription)")
      self.continuation?.resume(throwing: error)
      return
    }

    if authorizationError.code == .canceled {
      // Either the system doesn't find any credentials and the request ends silently, or the user cancels the request.
      // This is a good time to show a traditional login form, or ask the user to create an account.
      self.logger.info("Request canceled.")
      self.continuation?.resume(throwing: authorizationError)
    } else {
      // Another ASAuthorization error.
      // Note: The userInfo dictionary contains useful information.
      self.logger.error("Error: \((error as NSError).userInfo)")
      self.continuation?.resume(throwing: error as NSError)
    }
  }

  public func presentationAnchor(for _: ASAuthorizationController) -> ASPresentationAnchor {
    return self.authenticationAnchor!
  }

  public func authorizationController(controller _: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
    switch authorization.credential {
    case let credentialRegistration as ASAuthorizationPlatformPublicKeyCredentialRegistration:
      self.handleCredentialRegistration(credentialRegistration)
    case let credentialAssertion as ASAuthorizationPlatformPublicKeyCredentialAssertion:
      self.handleCredentialAssertion(credentialAssertion)
    default:
      self.continuation?.resume(throwing: PasskeyAuthError.ReceivedUnknownAuthorizationType)
    }
  }

  // Private functions

  private func handleCredentialAssertion(_ assertion: ASAuthorizationPlatformPublicKeyCredentialAssertion) {
    self.logger.info("A passkey was used to sign in")

    guard let signature = assertion.signature else {
      self.continuation?.resume(throwing: PasskeyAuthError.MissingSignature)
      return
    }
    guard let authenticatorData = assertion.rawAuthenticatorData else {
      self.continuation?.resume(throwing: PasskeyAuthError.MissingAuthenticatorData)
      return
    }
    guard let userID = assertion.userID else {
      self.continuation?.resume(throwing: PasskeyAuthError.MissingAuthenticatorData)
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

    if let payloadJSONData = try? JSONSerialization.data(withJSONObject: payload, options: .fragmentsAllowed) {
      guard let payloadJSONText = String(data: payloadJSONData, encoding: .utf8) else { return }
      self.assertion = payloadJSONText
      if let assertion = self.assertion {
        self.continuation?.resume(returning: assertion)
      } else {
        // TODO: make error more specific
        self.continuation?.resume(throwing: PasskeyStorageError.writeError)
      }
    }
  }

  private func handleCredentialRegistration(_ registration: ASAuthorizationPlatformPublicKeyCredentialRegistration) {
    self.logger.info("A new passkey was registered")

    guard let attestationObject = registration.rawAttestationObject else { return }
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

    if let payloadJSONData = try? JSONSerialization.data(withJSONObject: payload, options: .fragmentsAllowed) {
      guard let payloadJSONText = String(data: payloadJSONData, encoding: .utf8) else { return }
      self.attestation = payloadJSONText

      if let attestation = self.attestation {
        self.continuation?.resume(returning: attestation)
      } else {
        // TODO: make error more specific
        self.continuation?.resume(throwing: PasskeyStorageError.writeError)
      }
    }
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
}
