//
//  PortalTheme.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI
import UIKit

extension Color {
  /// A color that follows light and dark mode. Values are RRGGBBAA.
  init(light: UInt32, dark: UInt32) {
    self.init(uiColor: UIColor { traits in
      UIColor(rgba: traits.userInterfaceStyle == .dark ? dark : light)
    })
  }
}

private extension UIColor {
  convenience init(rgba: UInt32) {
    self.init(
      red: CGFloat((rgba >> 24) & 0xFF) / 255,
      green: CGFloat((rgba >> 16) & 0xFF) / 255,
      blue: CGFloat((rgba >> 8) & 0xFF) / 255,
      alpha: CGFloat(rgba & 0xFF) / 255
    )
  }
}

/// Portal's type: Host Grotesk for what people read, Martian Mono for what people copy.
/// Sizes grow with the text size set on the phone.
enum PortalFont {
  static let title = sans("SemiBold", 24, .title)
  static let header = sans("SemiBold", 15, .headline)
  static let button = sans("Medium", 15, .body)
  static let link = sans("Medium", 14, .body)
  static let rowTitle = sans("Medium", 14, .body)
  static let body = sans("Regular", 14, .body)
  static let row = sans("Regular", 13, .callout)
  static let rowStrong = sans("SemiBold", 13, .callout)
  static let caption = sans("Regular", 12, .caption)
  static let captionStrong = sans("Medium", 12, .caption)

  static var code: Font { mono(11, .caption1) }
  static var amount: Font { mono(26, .largeTitle) }

  /// Every font name used above. A test checks that each one is in the app, because a missing
  /// font falls back to the system one without any error.
  static let names = ["HostGrotesk-Regular", "HostGrotesk-Medium", "HostGrotesk-SemiBold", "MartianMono-SemiExpandedRegular"]

  private static func sans(_ weight: String, _ size: CGFloat, _ style: Font.TextStyle) -> Font {
    .custom("HostGrotesk-\(weight)", size: size, relativeTo: style)
  }

  /// Portal sets Martian Mono at 87.5% width, which is an axis of the font and not a named style.
  /// The name is the one iOS gives this font file, whatever width is asked for.
  private static func mono(_ size: CGFloat, _ style: UIFont.TextStyle) -> Font {
    let widthAxis = 0x7764_7468 // "wdth"
    let descriptor = UIFontDescriptor(fontAttributes: [
      .name: "MartianMono-SemiExpandedRegular",
      UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [widthAxis: 87.5]
    ])
    let font = UIFont(descriptor: descriptor, size: size)
    return Font(UIFontMetrics(forTextStyle: style).scaledFont(for: font))
  }
}

/// What a color says about a state. Always shown next to a word, never alone.
enum Tone {
  case neutral, running, success, attention, danger

  var color: Color {
    switch self {
    case .neutral: return PortalColor.icon
    case .running: return PortalColor.accent
    case .success: return PortalColor.success
    case .attention: return PortalColor.amber
    case .danger: return PortalColor.danger
    }
  }
}

/// Shows a component in light and dark, one above the other.
struct ThemePreview<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    VStack(spacing: 0) {
      ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
        VStack(spacing: PortalSpace.m) { content }
          .padding(PortalSpace.l)
          .frame(maxWidth: .infinity)
          .background(PortalColor.page)
          .environment(\.colorScheme, scheme)
      }
    }
  }
}
