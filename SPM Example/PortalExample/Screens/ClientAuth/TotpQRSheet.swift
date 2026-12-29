//
//  TotpQRSheet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import PortalSwift
import SwiftUI

/// Shows the setup link as a QR code, for an authenticator app on another phone.
struct TotpQRSheet: View {
  let link: String
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: PortalSpace.l) {
      ScreenTitle(title: "Scan this code", subtitle: "Use an authenticator app. Anyone who scans it can make your codes.")
      if let image = try? portalTotpQrCodeImage(otpAuthUrl: link) {
        Image(uiImage: image)
          .interpolation(.none)
          .resizable()
          .scaledToFit()
          .frame(maxWidth: 260)
          .accessibilityLabel("QR code")
          .accessibilityIdentifier("sheet.totpQr.image")
      } else {
        Notice(tone: .danger, title: "No QR code", message: "The setup link isn't valid.")
      }
      Button("Done") { dismiss() }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("sheet.totpQr.done")
    }
    .padding(PortalSpace.l)
    .padding(.top, PortalSpace.m)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(PortalColor.page.ignoresSafeArea())
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
  }
}
