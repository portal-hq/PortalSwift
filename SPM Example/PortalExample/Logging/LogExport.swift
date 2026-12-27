//
//  LogExport.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// A log written out as a text file that anyone can read. It holds what the two switches show.
struct LogExport {
  let entries: [LogEntry]
  let showsSensitive: Bool
  let showsSDKDebug: Bool
  let config: ConfigSnapshot

  init(entries: [LogEntry], visibility: LogVisibility.Choice, config: ConfigSnapshot) {
    self.entries = entries.filter(visibility.includes)
    showsSensitive = visibility.showsSensitive
    showsSDKDebug = visibility.showsSDKDebug
    self.config = config
  }

  /// What the file has in it, for the person who is about to share it.
  var contents: [(label: String, value: String)] {
    [
      ("Lines", "\(entries.count)"),
      ("Sensitive data", showsSensitive ? "Shown" : "Hidden"),
      ("SDK debug lines", showsSDKDebug ? "Included" : "Left out")
    ]
  }

  var text: String {
    let header = ["Portal example log"] + contents.map { "\($0.label): \($0.value)" } + ["Config: \(ResultTree(config).json)"]
    let lines = entries.map { entry in
      [
        entry.date.formatted(Date.logStyle), entry.level.rawValue.uppercased(), entry.source.title, entry.run?.useCaseID,
        entry.message.text(showingSensitive: showsSensitive)
      ].compactMap { $0 }.joined(separator: "  ")
    }
    return (header + [""] + lines).joined(separator: "\n") + "\n"
  }

  /// Writes the file. The one from last time is removed, so shared logs don't pile up.
  func write(to folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("SharedLogs")) throws -> URL {
    try? FileManager.default.removeItem(at: folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let name = "portal-example-log" + (showsSensitive ? "-with-sensitive-data" : "") + ".txt"
    let file = folder.appendingPathComponent(name)
    try Data(text.utf8).write(to: file)
    return file
  }
}
