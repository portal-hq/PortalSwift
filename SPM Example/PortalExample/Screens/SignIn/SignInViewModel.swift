//
//  SignInViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

@MainActor
final class SignInViewModel: ObservableObject {
  @Published var username = ""
  @Published private(set) var isWorking = false
  @Published private(set) var error: String?

  private let session: SessionStore
  private let router: AppRouter
  private let log: AppLog

  init(session: SessionStore, router: AppRouter, log: AppLog) {
    self.session = session
    self.router = router
    self.log = log
  }

  var canSubmit: Bool { !isWorking && !trimmedUsername.isEmpty }

  func signIn() async {
    await submit { try await self.session.signIn(username: self.trimmedUsername) }
  }

  func signUp(isAccountAbstracted: Bool) async {
    await submit { try await self.session.signUp(username: self.trimmedUsername, isAccountAbstracted: isAccountAbstracted) }
  }

  func signInWithPortal() { router.open(.clientAuth) }

  func skip() { router.show(.home) }

  private var trimmedUsername: String { username.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func submit(_ request: () async throws -> Void) async {
    isWorking = true
    error = nil
    defer { isWorking = false }
    do {
      try await request()
      router.show(.home)
    } catch {
      self.error = error.displayMessage
      log.write(.error, .app, "Couldn't sign in. \(error.displayType): \(error.displayMessage)")
    }
  }
}
