//
//  HistoryExport.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

/// Everything the app still knows, in one file: each run with its config, then the whole log.
struct HistoryExport: TextExport {
  let name = "portal-example-all"
  /// The newest first.
  let runs: [RunExport]
  let log: LogExport

  var visibility: LogVisibility.Choice { log.visibility }

  init(runs: [RunRecord], log: LogExport, title: (RunRecord) -> String) {
    self.log = log
    self.runs = runs.reversed().map { RunExport(title: title($0), record: $0, log: [], visibility: log.visibility) }
  }

  var contents: [(label: String, value: String)] { [("Runs", "\(runs.count)")] + log.contents }

  var text: String {
    let line = "\n" + String(repeating: "=", count: 72) + "\n\n"
    // Saving a run leaves its sensitive values out, whatever the switch says.
    let note = visibility.showsSensitive ? ["Runs from before the app was opened have no sensitive values.\n"] : []
    return ([log.text] + note + runs.map(\.text)).joined(separator: line)
  }
}
