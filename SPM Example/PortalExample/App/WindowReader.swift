//
//  WindowReader.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI
import UIKit

/// Reports the window it is in. The SDK needs one to show Google and passkey prompts.
struct WindowReader: UIViewRepresentable {
  let onWindow: (UIWindow) -> Void

  func makeUIView(context _: Context) -> UIView { ReaderView(onWindow: onWindow) }
  func updateUIView(_: UIView, context _: Context) {}

  private final class ReaderView: UIView {
    let onWindow: (UIWindow) -> Void

    init(onWindow: @escaping (UIWindow) -> Void) {
      self.onWindow = onWindow
      super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("Not used with storyboards") }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if let window { onWindow(window) }
    }
  }
}
