//
//  BackupUseCases.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift

/// Backing up, recovering and ejecting work the same way for every method, so each one is a line here.
@MainActor
func backupUseCases(
  _ connection: PortalConnection, server: CipherTextStoring & EjectPermitting, signing: SigningCalls
) -> [UseCase] {
  let backups = BackupAPI(connection: connection)
  let ejects = EjectAPI(connection: connection)
  let firebase = FirebaseAccount()

  func backUp(_ id: String, _ method: BackupMethods) -> UseCase {
    BackUpWallet(id: id, method: method, backups: backups, cipherTexts: server)
  }
  func recover(_ id: String, _ method: BackupMethods) -> UseCase {
    RecoverWallet(id: id, method: method, backups: backups, cipherTexts: server)
  }
  func eject(_ id: String, _ method: BackupMethods, _ scope: EjectKeys.Scope) -> UseCase {
    EjectKeys(id: id, method: method, scope: scope, backups: backups, ejects: ejects, server: server, signing: signing)
  }

  return [
    backUp("backup.password.backup", .Password),
    recover("backup.password.recover", .Password),
    backUp("backup.icloud.backup", .iCloud),
    recover("backup.icloud.recover", .iCloud),
    backUp("backup.gdrive.backup", .GoogleDrive),
    recover("backup.gdrive.recover", .GoogleDrive),
    backUp("backup.passkey.backup", .Passkey),
    recover("backup.passkey.recover", .Passkey),
    FirebaseSignIn(id: "backup.firebase.signUp", action: .signUp, account: firebase),
    FirebaseSignIn(id: "backup.firebase.signIn", action: .signIn, account: firebase),
    FirebaseSignIn(id: "backup.firebase.signOut", action: .signOut, account: firebase),
    backUp("backup.firebase.backup", .Firebase),
    recover("backup.firebase.recover", .Firebase),
    AddSolanaAndBackUp(backups: backups, cipherTexts: server),
    eject("eject.password.ethereum", .Password, .ethereum),
    eject("eject.password.all", .Password, .all),
    eject("eject.firebase", .Firebase, .all)
  ]
}
