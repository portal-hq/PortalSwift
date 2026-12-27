//
//  LogExport.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// A log written out as text that anyone can read.
struct LogExport: TextExport {
  let name = "portal-example-log"
  let entries: [LogEntry]
  let visibility: LogVisibility.Choice
  let config: ConfigSnapshot

  init(entries: [LogEntry], visibility: LogVisibility.Choice, config: ConfigSnapshot) {
    self.entries = entries.filter(visibility.includes)
    self.visibility = visibility
    self.config = config
  }

  var contents: [(label: String, value: String)] { [("Lines", "\(entries.count)")] + visibility.rows }

  var text: String {
    let header = contents + config.rows(showingSensitive: visibility.showsSensitive)
    let lines = entries.map { $0.line(showingSensitive: visibility.showsSensitive) }
    return (["Portal example log"] + header.map { "\($0.label): \($0.value)" } + [""] + lines).joined(separator: "\n") + "\n"
  }
}

extension LogEntry {
  /// The entry on one line, with its time first.
  func line(showingSensitive: Bool) -> String {
    [
      date.formatted(Date.logStyle), level.rawValue.uppercased(), source.title, run?.useCaseID,
      message.text(showingSensitive: showingSensitive)
    ].compactMap { $0 }.joined(separator: "  ")
  }
}
