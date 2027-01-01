//
//  SharedFile.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Foundation

/// A file that is ready to leave the app, and what is in it.
struct SharedFile: Identifiable {
  let url: URL
  let contents: [(label: String, value: String)]
  var id: URL { url }
}

/// Something that can be shared as a text file. It holds what the two log switches show.
protocol TextExport {
  /// The file's name without its ending.
  var name: String { get }
  var visibility: LogVisibility.Choice { get }
  /// What the file has in it, for the person who is about to share it.
  var contents: [(label: String, value: String)] { get }
  var text: String { get }
}

extension TextExport {
  /// Writes the file. The one from last time is removed, so shared files don't pile up.
  func write(to folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Shared")) throws -> SharedFile {
    try? FileManager.default.removeItem(at: folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent(name + (visibility.showsSensitive ? "-with-sensitive-data" : "") + ".txt")
    try Data(text.utf8).write(to: file)
    return SharedFile(url: file, contents: contents)
  }
}

extension LogVisibility.Choice {
  /// The two switches, as every shared file states them.
  var rows: [(label: String, value: String)] {
    [("Sensitive data", showsSensitive ? "Shown" : "Hidden"), ("SDK debug lines", showsSDKDebug ? "Included" : "Left out")]
  }
}
