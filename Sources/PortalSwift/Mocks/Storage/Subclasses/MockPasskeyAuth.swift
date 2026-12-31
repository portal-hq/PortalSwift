//
//  MockPasskeyAuth.swift
//
//
//  Created by Blake Williams on 3/30/24.
//

import Foundation

@available(iOS 16, *)
class MockPasskeyAuth: PasskeyAuth {
  override func signUpWith(_: RegistrationOptions) {
    self.takeWaitingCaller()?.resume(returning: MockConstants.mockPasskeyAttestation)
  }

  override func signInWith(_: AuthenticationOptions, preferImmediatelyAvailableCredentials _: Bool) {
    self.takeWaitingCaller()?.resume(returning: MockConstants.mockPasskeyAssertion)
  }

  /// Clears the waiting caller before resuming it, as `PasskeyAuth` does, so no resumed
  /// continuation is left behind for the next prompt.
  private func takeWaitingCaller() -> CheckedContinuation<String, Error>? {
    let continuation = self.continuation
    self.continuation = nil
    return continuation
  }
}
