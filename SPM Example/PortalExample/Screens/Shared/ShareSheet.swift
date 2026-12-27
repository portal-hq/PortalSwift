//
//  ShareSheet.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

/// A file that is ready to leave the app, and what is in it.
struct SharedFile: Identifiable {
  let url: URL
  let contents: [(label: String, value: String)]
  var id: URL { url }
}

/// Says what a file has in it before it is shared.
struct ShareSheet: View {
  let file: SharedFile
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: PortalSpace.m) {
      ScreenTitle(title: "Share this file?", subtitle: "The two switches decide what it has in it.")
      Card {
        ForEach(file.contents, id: \.label) { row in
          if row.label != file.contents.first?.label { RowDivider() }
          KeyValueRow(label: row.label, value: row.value)
            .accessibilityElement(children: .combine)
        }
      }
      ShareLink("Share", item: file.url)
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier("sheet.share.send")
      Button("Cancel") { dismiss() }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityIdentifier("sheet.share.cancel")
    }
    .padding(PortalSpace.l)
    .padding(.top, PortalSpace.m)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(PortalColor.page.ignoresSafeArea())
    .presentationDetents([.medium])
    .presentationDragIndicator(.visible)
  }
}
