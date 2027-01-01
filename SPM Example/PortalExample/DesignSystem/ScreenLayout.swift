//
//  ScreenLayout.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// The frame every screen shares: the environment band, a header, an optional strip that stays in
/// place, and the scrolling content.
struct ScreenLayout<Leading: View, Trailing: View, Pinned: View, Content: View>: View {
  let bandText: String
  let bandColor: Color
  var title = ""
  /// The Portal logo in place of a title.
  var showsLogo = false
  @ViewBuilder let leading: Leading
  @ViewBuilder let trailing: Trailing
  @ViewBuilder let pinned: Pinned
  @ViewBuilder let content: Content

  var body: some View {
    VStack(spacing: 0) {
      Text(bandText)
        .font(PortalFont.captionStrong)
        .foregroundColor(PortalColor.faint)
        .padding(.bottom, PortalSpace.xs)
      bandColor.frame(height: 2)

      ZStack {
        if showsLogo {
          Image("PortalMark").resizable().scaledToFit().frame(height: 24).foregroundColor(PortalColor.ink).accessibilityHidden(true)
        } else {
          Text(title).font(PortalFont.header).foregroundColor(PortalColor.ink)
        }
        HStack {
          leading
          Spacer()
          trailing
        }
      }
      .frame(minHeight: PortalSize.touchTarget)
      .padding(.horizontal, PortalSpace.l)

      pinned

      ScrollView {
        VStack(alignment: .leading, spacing: PortalSpace.m) { content }
          .padding(PortalSpace.l)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .scrollDismissesKeyboard(.immediately)
    }
    .background(PortalColor.page.ignoresSafeArea())
    .toolbar(.hidden, for: .navigationBar)
  }
}

/// The large title at the top of a screen, with one line that explains it.
struct ScreenTitle: View {
  let title: String
  let subtitle: String

  var body: some View {
    VStack(alignment: .leading, spacing: PortalSpace.xs) {
      Text(title).font(PortalFont.title).foregroundColor(PortalColor.ink).accessibilityAddTraits(.isHeader)
      Text(subtitle).font(PortalFont.body).foregroundColor(PortalColor.muted)
    }
  }
}

/// The arrow in a header that goes back one screen.
struct BackButton: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    Button { dismiss() } label: {
      Image(systemName: "chevron.left")
        .font(.system(size: 16, weight: .semibold))
        .foregroundColor(PortalColor.ink)
        .frame(width: PortalSize.touchTarget, height: PortalSize.touchTarget, alignment: .leading)
        .contentShape(Rectangle())
    }
    .accessibilityLabel("Back")
    .accessibilityIdentifier("nav.back")
    .background(SwipeBack())
  }
}

/// Keeps the swipe-back gesture, which iOS turns off when the navigation bar is hidden.
private struct SwipeBack: UIViewControllerRepresentable {
  func makeUIViewController(context _: Context) -> Controller { Controller() }
  func updateUIViewController(_: Controller, context _: Context) {}

  final class Controller: UIViewController, UIGestureRecognizerDelegate {
    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      navigationController?.interactivePopGestureRecognizer?.delegate = self
    }

    func gestureRecognizerShouldBegin(_: UIGestureRecognizer) -> Bool {
      (navigationController?.viewControllers.count ?? 0) > 1
    }
  }
}

#Preview {
  ScreenLayout(bandText: "Staging · Self-managed backups", bandColor: PortalColor.bandStaging, title: "Signing") {
    BackButton()
  } trailing: {
    Button("Logs") {}.buttonStyle(LinkButtonStyle())
  } pinned: {
    StatusStrip(tone: .success, text: "Passed", detail: "2 checks · 4.2 s")
  } content: {
    ScreenTitle(title: "Personal sign", subtitle: "Signs a message.")
    Button("Run") {}.buttonStyle(PrimaryButtonStyle())
  }
}
