//
//  SuiteRunViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Combine
import Foundation

/// One run of a suite, while it goes on and after it.
@MainActor
final class SuiteRunViewModel: ObservableObject {
  let run: SuiteRun
  @Published var fileToShare: SharedFile?
  @Published private(set) var problem: String?

  private let router: AppRouter
  private var change: AnyCancellable?

  init(run: SuiteRun, router: AppRouter) {
    self.run = run
    self.router = router
    change = run.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
  }

  /// The parts of the suite, in the order they run.
  var parts: [(title: String, cases: [SuiteCase])] {
    run.cases.reduce(into: []) { parts, test in
      if parts.last?.title == test.part {
        parts[parts.count - 1].cases.append(test)
      } else {
        parts.append((test.part, [test]))
      }
    }
  }

  func open(_ test: SuiteCase) {
    if let record = test.record { router.open(.run(record.id)) }
  }

  func share(_ visibility: LogVisibility.Choice) {
    do {
      fileToShare = try SanityReport(run: run, visibility: visibility).write()
      problem = nil
    } catch {
      problem = error.displayMessage
    }
  }
}
