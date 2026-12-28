//
//  FirebaseAccount.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import FirebaseAuth
import FirebaseCore

/// The user's Firebase account. Your app probably has one already: Portal only needs its ID token.
struct FirebaseAccount: FirebaseSigningIn {
  /// False when the build has no `GoogleService-Info.plist`.
  static var isSetUp: Bool { FirebaseApp.app() != nil }

  var email: String? { Auth.auth().currentUser?.email }

  func signUp(email: String, password: String) async throws {
    try await Auth.auth().createUser(withEmail: email, password: password)
  }

  func signIn(email: String, password: String) async throws {
    try await Auth.auth().signIn(withEmail: email, password: password)
  }

  func signOut() throws {
    try Auth.auth().signOut()
  }
}

/// What the Firebase use cases need. Tests replace it with a fake.
protocol FirebaseSigningIn {
  /// `nil` when nobody is signed in.
  var email: String? { get async }
  func signUp(email: String, password: String) async throws
  func signIn(email: String, password: String) async throws
  func signOut() async throws
}
