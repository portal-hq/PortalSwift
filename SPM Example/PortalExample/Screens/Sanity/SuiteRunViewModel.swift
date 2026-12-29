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

  /// What only the person knows, like the email address of a magic link.
  @Published var typed = ""

  private let suites: SuiteRunner
  private let runner: UseCaseRunning
  private let router: AppRouter
  private var change: AnyCancellable?

  init(run: SuiteRun, suites: SuiteRunner, runner: UseCaseRunning, router: AppRouter) {
    self.run = run
    self.suites = suites
    self.runner = runner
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

  var canGoOn: Bool { suites.canGoOn(run) }
  func goOn() { suites.goOn(run) }

  var canRunFailuresAgain: Bool { !run.failures.isEmpty && !suites.isRunning }
  func runFailuresAgain() { router.open(.suiteRun(suites.runFailuresAgain(of: run).id)) }

  func continuePaused(_ pause: SuiteRun.Pause) {
    pause.answer(.goOn(typed: typed.trimmingCharacters(in: .whitespaces)))
    typed = ""
  }

  /// Old runs are gone, while the suite is still there.
  func canOpen(_ test: SuiteCase) -> Bool { test.ending?.runID.flatMap(runner.record) != nil }

  func open(_ test: SuiteCase) {
    if let id = test.ending?.runID { router.open(.run(id)) }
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
