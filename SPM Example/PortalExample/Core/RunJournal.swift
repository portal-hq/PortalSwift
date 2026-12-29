//
//  RunJournal.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// Keeps every run on the device, with its sensitive values left out. The test runner on a Mac
/// reads the results from here, and a run that the app didn't survive isn't lost.
struct RunJournal {
  private let longest = 200
  /// The runs that ended, the newest last.
  private let ended: JSONLines<RunRecord>
  /// The run that is going on, already written down as a crash. It is removed when the run ends, so
  /// it is only found at launch if the app closed before that.
  private let started: JSONLines<RunRecord>

  init(folder: URL) {
    ended = JSONLines(file: folder.appendingPathComponent("runs.jsonl"))
    started = JSONLines(file: folder.appendingPathComponent("started.jsonl"))
  }

  func begin(_ asCrashed: RunRecord) throws {
    try started.append([asCrashed])
  }

  func end(_ record: RunRecord) throws {
    try ended.append([record])
    try started.remove()
  }

  /// The runs of earlier launches, the newest last, and the one that was going on when the app
  /// closed. Call it once, at launch.
  func load() throws -> (ended: [RunRecord], crashed: RunRecord?) {
    let all = ended.read()
    let newest = Array(all.suffix(longest))
    if all.count > longest {
      try ended.remove()
      try ended.append(newest)
    }
    guard let crashed = started.read().last else { return (newest, nil) }
    try end(crashed)
    return (newest, crashed)
  }
}
