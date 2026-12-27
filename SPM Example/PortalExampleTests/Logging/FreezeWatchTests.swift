//
//  FreezeWatchTests.swift
//  PortalExampleTests
//
//  Created by Ahmed Ragab
//

@testable import PortalExample
import XCTest

@MainActor
final class FreezeWatchTests: XCTestCase {
  func testReportsABlockedMainThreadAndNothingAfterStop() async throws {
    let reported = expectation(description: "One freeze")
    let watch = FreezeWatch(limit: 0.4) { duration in
      XCTAssertGreaterThan(duration, 0.4)
      reported.fulfill()
    }
    watch.start()
    try await Task.sleep(nanoseconds: 200_000_000)
    blockTheMainThread()
    await fulfillment(of: [reported], timeout: 2)

    watch.stop()
    blockTheMainThread()
    try await Task.sleep(nanoseconds: 200_000_000)
  }

  private func blockTheMainThread() { usleep(700_000) }
}
