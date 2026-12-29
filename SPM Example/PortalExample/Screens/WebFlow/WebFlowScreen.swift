//
//  WebFlowScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// A dApp in the SDK's web view, on top of whatever screen it was opened from.
struct WebFlowScreen: View {
  @ObservedObject var model: WebFlowViewModel

  var body: some View {
    AppScreen(title: "dApp browser") {
      Button("Done") { model.done() }
        .buttonStyle(LinkButtonStyle())
        .accessibilityIdentifier("web.done")
    } pinned: {
      page
    } content: {
      EmptyView()
    }
  }

  /// Pinned, because the page scrolls by itself.
  private var page: some View {
    VStack(spacing: PortalSpace.m) {
      LabeledField(label: model.isLoaded ? "Address" : "Loading…", text: $model.address, id: "web.url")
        .keyboardType(.URL)
        .submitLabel(.go)
        .onSubmit { model.go() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(model.isLoaded ? "web.loaded" : "web.loading")
      if let viewController = model.page?.viewController {
        Embedded(viewController: viewController)
          .frame(maxHeight: .infinity)
          .clipShape(RoundedRectangle(cornerRadius: PortalRadius.card))
          .overlay(RoundedRectangle(cornerRadius: PortalRadius.card).stroke(PortalColor.line))
      }
      if let problem = model.problem {
        Notice(tone: .danger, title: "The page reported an error", message: problem)
      }
      HStack(spacing: PortalSpace.m) {
        Button("Reload") { model.reload() }
          .accessibilityIdentifier("web.reload")
        Button("Open in browser") { model.openInBrowser() }
          .accessibilityIdentifier("web.openInBrowser")
      }
      .buttonStyle(SecondaryButtonStyle())
    }
    .padding(PortalSpace.l)
    .layoutPriority(1)
  }
}

/// A view controller of UIKit inside a SwiftUI screen.
private struct Embedded: UIViewControllerRepresentable {
  let viewController: UIViewController

  func makeUIViewController(context _: Context) -> UIViewController { viewController }
  func updateUIViewController(_: UIViewController, context _: Context) {}
}
