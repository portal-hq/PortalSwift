//
//  FeatureGroupViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

@MainActor
final class FeatureGroupViewModel: ObservableObject {
  struct Row: Identifiable {
    let entry: CatalogEntry
    let lockReason: String?
    let lastOutcome: RunOutcome?
    var id: String { entry.id }
  }

  let title: String
  @Published private(set) var rows: [Row] = []

  private let entries: [CatalogEntry]
  private let appState: AppStateStore
  private let runner: UseCaseRunning
  private let router: AppRouter

  init(group: Catalog.Group, entries: [CatalogEntry], appState: AppStateStore, runner: UseCaseRunning, router: AppRouter) {
    title = group.title
    self.entries = entries
    self.appState = appState
    self.runner = runner
    self.router = router
    load()
  }

  /// Called each time the screen appears, because a run may have ended since.
  func load() {
    rows = entries.map {
      Row(entry: $0, lockReason: $0.lockReason(in: appState.state), lastOutcome: runner.lastRecord(of: $0.id)?.outcome)
    }
  }

  func open(_ row: Row) { router.open(.useCase(row.id)) }
}
