//
//  AppSettings.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation
import SwiftUI

/// The options in use, and where they are saved.
@MainActor
final class AppSettings: ObservableObject {
  private static let key = "appOptions"

  /// What the app uses now: the saved options, with this launch's changes on top.
  @Published private(set) var options: AppOptions
  private var saved: AppOptions
  private let store: UserDefaults

  init(store: UserDefaults, launch: LaunchOptions, firstLaunch: AppOptions) {
    self.store = store
    saved = store.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(AppOptions.self, from: $0) } ?? firstLaunch
    options = launch.applied(to: saved)
  }

  func set<Value>(_ option: WritableKeyPath<AppOptions, Value>, to value: Value) {
    options[keyPath: option] = value
    saved[keyPath: option] = value
    store.set(try? JSONEncoder().encode(saved), forKey: Self.key)
  }

  func binding<Value>(_ option: WritableKeyPath<AppOptions, Value>) -> Binding<Value> {
    Binding { self.options[keyPath: option] } set: { self.set(option, to: $0) }
  }
}
