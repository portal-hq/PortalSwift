//
//  FirebaseSignIn.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

/// Signs the user in to Firebase, which keeps the key of a Firebase backup for them.
struct FirebaseSignIn: UseCase {
  enum Action { case signUp, signIn, signOut }

  let id: String
  let action: Action
  let account: FirebaseSigningIn

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    switch action {
    case .signUp: try await account.signUp(email: run.input("email"), password: run.input("password"))
    case .signIn: try await account.signIn(email: run.input("email"), password: run.input("password"))
    case .signOut: try await account.signOut()
    }
    let email = await account.email
    return UseCaseOutput(Report(signedIn: email != nil, email: email))
  }

  private struct Report {
    let signedIn: Bool
    let email: String?
  }
}
