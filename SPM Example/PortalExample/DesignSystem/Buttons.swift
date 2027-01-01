//
//  Buttons.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// The one main action of a screen.
struct PrimaryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(PortalFont.button)
      .foregroundColor(PortalColor.onAccent)
      .frame(maxWidth: .infinity, minHeight: PortalSize.touchTarget)
      .background(LinearGradient(colors: [PortalColor.primaryFrom, PortalColor.primaryTo], startPoint: .leading, endPoint: .trailing))
      .clipShape(RoundedRectangle(cornerRadius: PortalRadius.control))
      .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
  }
}

/// Every other action.
struct SecondaryButtonStyle: ButtonStyle {
  var isDestructive = false
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(PortalFont.link)
      .foregroundColor(isDestructive ? PortalColor.danger : PortalColor.ink)
      .frame(maxWidth: .infinity, minHeight: PortalSize.touchTarget)
      .background(configuration.isPressed ? PortalColor.chip : PortalColor.card)
      .clipShape(RoundedRectangle(cornerRadius: PortalRadius.control))
      .overlay(RoundedRectangle(cornerRadius: PortalRadius.control).stroke(PortalColor.line))
      .opacity(isEnabled ? 1 : 0.5)
  }
}

/// A text-only action, as in a header.
struct LinkButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(PortalFont.link)
      .foregroundColor(PortalColor.accentText)
      .frame(minWidth: PortalSize.touchTarget, minHeight: PortalSize.touchTarget)
      .contentShape(Rectangle())
      .opacity(configuration.isPressed ? 0.6 : 1)
  }
}

#Preview {
  ThemePreview {
    Button("Run") {}.buttonStyle(PrimaryButtonStyle())
    Button("Run") {}.buttonStyle(PrimaryButtonStyle()).disabled(true)
    Button("Sign up") {}.buttonStyle(SecondaryButtonStyle())
    Button("Delete keychain") {}.buttonStyle(SecondaryButtonStyle(isDestructive: true))
    Button("Skip for now") {}.buttonStyle(LinkButtonStyle())
  }
}
