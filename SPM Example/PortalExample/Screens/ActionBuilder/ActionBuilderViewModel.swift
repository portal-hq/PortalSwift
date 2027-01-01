//
//  ActionBuilderViewModel.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Combine
import Foundation

/// The use-case screen for Perps and Borrow actions, with two things more: presets that fill in the
/// action, and a review of what it does before anything is signed.
@MainActor
final class ActionBuilderViewModel: ObservableObject {
  let useCase: UseCaseViewModel
  @Published private(set) var presets: [ActionPreset] = []
  @Published private(set) var isLoading = false
  @Published private(set) var problem: String?
  /// The place of the chosen preset in the list.
  @Published var choice = "" { didSet { fillIn() } }
  /// What the user has to agree to.
  @Published var review: RealSpending?

  /// `nil` when there is nothing to choose, like for an action that is loaded by its ID.
  private let loadPresets: (([String: String]) async throws -> [ActionPreset])?
  private let reviews: ActionReviews
  private var subscriptions: Set<AnyCancellable> = []

  init(useCase: UseCaseViewModel, reviews: ActionReviews, presets: (([String: String]) async throws -> [ActionPreset])?) {
    self.useCase = useCase
    self.reviews = reviews
    loadPresets = presets
    reviews.$pending.map { $0.map(RealSpending.init) }.assign(to: &$review)
    // The wallet can still be loading when the screen opens.
    useCase.$state.map { !$0.isLoading && useCase.entry.lockReason(in: $0) == nil }.removeDuplicates().filter { $0 }
      .sink { [weak self] _ in Task { await self?.load() } }
      .store(in: &subscriptions)
  }

  var hasPresets: Bool { loadPresets != nil }

  var options: [ChoiceInputRow.Option] {
    presets.enumerated().map { .init(value: "\($0)", title: $1.title) }
  }

  func load() async {
    guard let loadPresets, !isLoading else { return }
    isLoading = true
    defer { isLoading = false }
    do {
      presets = try await loadPresets(useCase.inputs)
      problem = nil
    } catch {
      problem = error.displayMessage
    }
  }

  func sign() { reviews.sign() }
  func cancel() { reviews.cancel() }

  private func fillIn() {
    guard let index = Int(choice), presets.indices.contains(index) else { return }
    useCase.inputs.merge(presets[index].inputs) { $1 }
  }
}

private extension RealSpending {
  init(_ review: ActionReview) {
    self.init(
      title: "Sign this action?",
      message: "This signs on mainnet with your wallet and can't be undone.",
      button: "Sign and send",
      action: review.title,
      details: review.details.map { Detail(label: $0.label, value: $0.value) }
    )
  }
}
