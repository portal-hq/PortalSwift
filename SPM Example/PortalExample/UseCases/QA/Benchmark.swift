//
//  Benchmark.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Repeats one piece of work and says how long it took. A slow time never fails a run.
struct Benchmark: UseCase {
  /// One repeat. Only `work` is timed.
  struct Repeat {
    let work: () async throws -> Void
    var cleanUp: () async throws -> Void = {}
  }

  let id: String
  let history: BenchmarkHistory
  /// Everything that changes the times. Only results with the same settings are compared.
  let settings: () async -> String
  let prepare: (RunContext) async throws -> Repeat

  func run(_ run: RunContext) async throws -> UseCaseOutput {
    guard let repeats = try Int(run.input("repeats")), (1 ... 100).contains(repeats) else { throw WrongNumberOfRepeats() }
    var times: [Int] = []
    var problem: Error?
    for number in 1 ... repeats {
      do {
        try await run.step("Repeat \(number) of \(repeats)") {
          let one = try await prepare(run)
          let started = Date()
          try await one.work()
          times.append(Int(Date().timeIntervalSince(started) * 1000))
          try await one.cleanUp()
        }
      } catch let stopped as StoppedByUser {
        throw stopped
      } catch {
        problem = error
      }
    }
    guard let timing = Timing(milliseconds: times) else { throw problem ?? WrongNumberOfRepeats() }

    let settings = await settings()
    let last = history.last(of: id, with: settings)
    history.save(timing, of: id, with: settings)
    return UseCaseOutput(Report(
      averageMs: timing.average, medianMs: timing.median, p90Ms: timing.p90, fastestMs: timing.fastest, slowestMs: timing.slowest,
      previousAverageMs: last.map { "\($0.average)" } ?? "No earlier result", previousMedianMs: last.map { "\($0.median)" } ?? "No earlier result",
      repeats: repeats, failures: repeats - times.count, problem: problem.map { "\($0.displayType): \($0.displayMessage)" }, settings: settings
    ))
  }

  private struct Report {
    let averageMs: Int
    let medianMs: Int
    /// Nine out of ten were at least this fast.
    let p90Ms: Int
    let fastestMs: Int
    let slowestMs: Int
    /// From the last run with the same settings.
    let previousAverageMs: String
    let previousMedianMs: String
    let repeats: Int
    let failures: Int
    let problem: String?
    let settings: String
  }
}

/// How long the repeats took, in milliseconds.
struct Timing: Codable, Equatable {
  let average: Int
  let median: Int
  let p90: Int
  let fastest: Int
  let slowest: Int

  /// `nil` when there is nothing to count.
  init?(milliseconds: [Int]) {
    let sorted = milliseconds.sorted()
    guard let first = sorted.first, let last = sorted.last else { return nil }
    let middle = sorted.count / 2
    average = sorted.reduce(0, +) / sorted.count
    median = sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    p90 = sorted[(sorted.count * 9 + 9) / 10 - 1]
    fastest = first
    slowest = last
  }
}

struct WrongNumberOfRepeats: LocalizedError {
  var errorDescription: String? { "The number of repeats must be from 1 to 100" }
}

/// The last result of each benchmark, for each combination of settings.
struct BenchmarkHistory {
  let store: UserDefaults

  func last(of id: String, with settings: String) -> Timing? {
    store.data(forKey: key(id, settings)).flatMap { try? JSONDecoder().decode(Timing.self, from: $0) }
  }

  func save(_ timing: Timing, of id: String, with settings: String) {
    store.set(try? JSONEncoder().encode(timing), forKey: key(id, settings))
  }

  private func key(_ id: String, _ settings: String) -> String { "benchmark|\(id)|\(settings)" }
}
