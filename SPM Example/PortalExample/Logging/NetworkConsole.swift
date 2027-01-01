//
//  NetworkConsole.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Pulse
import PulseProxy
import PulseUI
import SwiftUI

/// Every request and response of the app, recorded by Pulse. It shows raw traffic, so it is never
/// part of a shared log.
struct NetworkConsole: View {
  /// Call it once, before the first request.
  static func startRecording() {
    URLSessionProxyDelegate.enableAutomaticRegistration()
    NetworkLogger.enableProxy()
  }

  var body: some View {
    NavigationStack { ConsoleView() }
  }
}
