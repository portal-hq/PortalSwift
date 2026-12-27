//
//  TimeLimit.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Waits for work, but only so long. The SDK's wallet operations can't be cancelled, so this stops
/// waiting without stopping the work.
enum TimeLimit {
  struct Exceeded: LocalizedError {
    let seconds: TimeInterval
    var errorDescription: String? { "Timed out after \(Int(seconds)) s" }
  }

  static func value<Value>(of work: Task<Value, some Error>, within seconds: TimeInterval) async throws -> Value {
    let results = AsyncStream<Result<Value, Error>> { stream in
      let timer = Task {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        stream.yield(.failure(Exceeded(seconds: seconds)))
      }
      Task {
        stream.yield(await work.result.mapError { $0 })
        timer.cancel()
      }
    }
    for await first in results {
      return try first.get()
    }
    throw CancellationError()
  }
}
