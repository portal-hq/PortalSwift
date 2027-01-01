//
//  FeatureGroupScreen.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import SwiftUI

struct FeatureGroupScreen: View {
  @StateObject private var model: FeatureGroupViewModel

  init(model: @autoclosure @escaping () -> FeatureGroupViewModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    AppScreen {
      ScreenTitle(title: model.title, subtitle: model.rows.count == 1 ? "1 use case" : "\(model.rows.count) use cases")
      UseCaseList(model: model)
    }
  }
}

/// The use cases of a group, each with its last result or the reason it can't run.
struct UseCaseList: View {
  @ObservedObject var model: FeatureGroupViewModel

  var body: some View {
    Card {
      ForEach(model.rows) { row in
        if row.id != model.rows.first?.id { RowDivider() }
        Button { model.open(row) } label: {
          NavigationRow(title: row.entry.title, subtitle: row.entry.summary) { detail(of: row) }
        }
        .accessibilityIdentifier("usecase.\(row.id).row")
      }
    }
    .onAppear { model.load() }
    Text("Each row shows the last result on this device.")
      .font(PortalFont.caption)
      .foregroundColor(PortalColor.faint)
  }

  @ViewBuilder private func detail(of row: FeatureGroupViewModel.Row) -> some View {
    if let reason = row.lockReason {
      Text(reason).font(PortalFont.caption).foregroundColor(PortalColor.muted)
    } else if let outcome = row.lastOutcome {
      StatusBadge(tone: outcome.tone, text: outcome.title)
    }
  }
}
