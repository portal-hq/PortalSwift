//
//  SettingsScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

struct SettingsScreen: View {
  @StateObject private var model: SettingsViewModel
  @EnvironmentObject private var settings: AppSettings

  init(model: @autoclosure @escaping () -> SettingsViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    AppScreen(title: "Settings") {
      SectionTitle(text: "Account")
      account
      SectionTitle(text: "SDK options")
      if let problem = model.problem {
        Notice(tone: .danger, title: "Not changed", message: problem)
      }
      sdkOptions
      SectionTitle(text: "Logs")
      Card {
        ChoiceInputRow(
          label: "SDK log level",
          options: LogLevel.allCases.map { .init(value: $0.rawValue, title: $0.rawValue.capitalized) },
          selection: settings.binding(\.logLevel).text
        )
        .accessibilityIdentifier("settings.logLevel")
      }
      SectionTitle(text: "Signing and real funds")
      Card {
        ToggleRow(title: "Ask before signing", isOn: settings.binding(\.askBeforeSigning))
          .accessibilityIdentifier("settings.askBeforeSigning")
        RowDivider()
        ToggleRow(title: "Confirm before mainnet actions", isOn: settings.binding(\.confirmRealFunds))
          .accessibilityIdentifier("settings.confirmRealFunds")
      }
      SectionTitle(text: "This device")
      device
      Button("Delete keychain") { model.deleteKeychain() }
        .buttonStyle(SecondaryButtonStyle(isDestructive: true))
        .accessibilityIdentifier("settings.deleteKeychain")
    }
  }

  private var account: some View {
    Card {
      KeyValueRow(label: "Environment", value: settings.options.environment.title)
      RowDivider()
      KeyValueRow(label: "Backups", value: settings.options.backupMode.title)
      RowDivider()
      KeyValueRow(label: "Account abstraction", value: model.isAccountAbstracted ? "On" : "Off")
      RowDivider()
      Text(model.isSignedIn ? "Sign out to change these." : "Change these when you sign in.")
        .font(PortalFont.row)
        .foregroundColor(PortalColor.faint)
        .padding(.horizontal, PortalSpace.l)
        .frame(minHeight: 40)
    }
  }

  private var sdkOptions: some View {
    Card {
      ToggleRow(title: "Enclave MPC", isOn: model.portalOption(\.useEnclave))
        .accessibilityIdentifier("settings.enclave")
      RowDivider()
      ToggleRow(title: "Presignatures", isOn: model.portalOption(\.usePresignatures))
        .accessibilityIdentifier("settings.presignatures")
      RowDivider()
      ToggleRow(title: "Pre-generated wallet", isOn: model.portalOption(\.usePreGeneratedWallet))
        .accessibilityIdentifier("settings.preGeneratedWallet")
      RowDivider()
      ChoiceInputRow(
        label: "Google Drive folder",
        options: GoogleDriveFolder.allCases.map { .init(value: $0.rawValue, title: $0.title) },
        selection: model.portalOption(\.googleDriveFolder).text
      )
      .accessibilityIdentifier("settings.gdriveFolder")
    }
  }

  private var device: some View {
    Card {
      KeyValueRow(label: "Device", value: model.device.name)
      RowDivider()
      KeyValueRow(label: "System", value: "iOS \(model.device.osVersion)")
      RowDivider()
      KeyValueRow(label: "Device ID", value: model.device.id, isCode: true, canCopy: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.deviceId")
      RowDivider()
      KeyValueRow(label: "App build", value: model.build.app)
      RowDivider()
      KeyValueRow(label: "SDK", value: model.build.sdk)
    }
  }
}

private extension GoogleDriveFolder {
  var title: String {
    switch self {
    case .appData: return "App data folder"
    case .appDataWithFallback: return "App data, then visible folder"
    case .visible: return "Visible folder"
    }
  }
}

private extension Binding where Value: RawRepresentable, Value.RawValue == String {
  /// A menu works with text.
  var text: Binding<String> {
    Binding<String> { wrappedValue.rawValue } set: { if let value = Value(rawValue: $0) { wrappedValue = value } }
  }
}
