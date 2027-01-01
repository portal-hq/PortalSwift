//
//  PortalExampleApp.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import FirebaseCore
import SwiftUI

@main
struct PortalExampleApp: App {
  private let launch: Result<AppDependencies, Error>

  init() {
    NetworkConsole.startRecording()
    // The Google file is optional. Only the Firebase backup needs it.
    if Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil {
      FirebaseApp.configure()
    }
    launch = Result { try AppDependencies(bundle: .main, defaults: .standard) }
  }

  var body: some Scene {
    WindowGroup {
      switch launch {
      case let .success(dependencies):
        RootView(dependencies: dependencies, router: dependencies.router, flow: dependencies.portalSignIn, approvals: dependencies.approvals, web: dependencies.web)
          .environmentObject(dependencies.settings)
          .environmentObject(dependencies.router)
          .environmentObject(dependencies.visibility)
      case let .failure(error):
        Notice(tone: .danger, title: "The app couldn't start", message: "\(error)").padding()
      }
    }
  }
}

/// Shows the screen the router asks for, with the log over it when it is open.
///
/// The log is a layer and not a full-screen cover, because a sheet that opens on top of a cover is
/// often missing from the accessibility tree, and then a test can't find it.
private struct RootView: View {
  let dependencies: AppDependencies
  @ObservedObject var router: AppRouter
  @ObservedObject var flow: ClientAuthFlow
  @ObservedObject var approvals: SigningApprovals
  @ObservedObject var web: WebFlowViewModel

  var body: some View {
    ZStack {
      screens.accessibilityHidden(router.isShowingLogs || web.page != nil)
      if web.page != nil {
        WebFlowScreen(model: web).accessibilityHidden(router.isShowingLogs).transition(.move(edge: .bottom))
      }
      if router.isShowingLogs {
        LogsScreen(model: dependencies.logs()).transition(.move(edge: .bottom))
      }
    }
    .animation(.default, value: router.isShowingLogs)
    .animation(.default, value: web.page == nil)
    .background(WindowReader { dependencies.connection.showPrompts(in: $0) })
    .onOpenURL { dependencies.open($0) }
    // Any screen can start a signature, and so can a dApp.
    .sheet(item: Binding { approvals.pending } set: { _ in }) { request in
      SigningSheet(
        request: request, networkName: dependencies.networkName(request.chainID),
        onApprove: approvals.approve, onReject: approvals.reject
      )
    }
    // Here and not on a screen, because a link can open the app anywhere.
    .alert(flow.question?.title ?? "", isPresented: Binding { flow.question != nil } set: { _ in }, presenting: flow.question) { question in
      Button(question.yes) { flow.answer(true) }.accessibilityIdentifier("alert.yes")
      Button("Cancel", role: .cancel) { flow.answer(false) }.accessibilityIdentifier("alert.no")
    } message: { Text($0.message) }
  }

  private var screens: some View {
    NavigationStack(path: $router.path) {
      Group {
        switch router.root {
        case .signIn: SignInScreen(model: dependencies.signIn())
        case .home: HomeScreen(model: dependencies.home())
        }
      }
      .navigationDestination(for: Route.self) { route in
        switch route {
        case let .group(id):
          if let model = dependencies.group(id) { FeatureGroupScreen(model: model) }
        case let .useCase(id):
          useCase(dependencies.useCase(id))
        case let .run(id):
          if let model = dependencies.run(id) { RunDetailScreen(model: model) }
        case let .rerun(id):
          useCase(dependencies.rerun(id))
        case .sanity: SanityScreen(model: dependencies.sanity())
        case let .suiteRun(id):
          if let model = dependencies.suiteRun(id) { SuiteRunScreen(model: model) }
        case .wallet: WalletScreen(model: dependencies.wallet())
        case .settings: SettingsScreen(model: dependencies.settingsScreen())
        case .clientAuth: ClientAuthScreen(model: dependencies.clientAuth())
        }
      }
    }
  }

  @ViewBuilder private func useCase(_ model: UseCaseViewModel?) -> some View {
    if let model {
      if model.entry.screen == .builder {
        ActionBuilderScreen(model: dependencies.actionBuilder(model))
      } else {
        UseCaseScreen(model: model)
      }
    }
  }
}
