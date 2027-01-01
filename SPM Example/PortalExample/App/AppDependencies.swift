//
//  AppDependencies.swift
//  PortalExample
//
//  Created by Ahmed Ragab
//

import Combine
import UIKit

/// Builds every object of the app once, at launch, and hands each one what it needs.
@MainActor
final class AppDependencies {
  let settings: AppSettings
  let session: SessionStore
  let connection = PortalConnection()
  let router = AppRouter()
  let portalSignIn = ClientAuthFlow()
  let visibility = LogVisibility()
  /// The signatures that wait for the user's OK.
  let approvals: SigningApprovals
  /// The dApp on top of the app.
  let web: WebFlowViewModel
  /// The Perps and Borrow actions that wait for the user's OK.
  let reviews: ActionReviews

  private let spec: ExampleSpec
  private let launch: LaunchOptions
  private let log: LogStore
  private let activity: ActivityLog
  private let config: () -> ConfigSnapshot
  private let runner: UseCaseRunner
  private let suites: SuiteRunner
  private let balances: BalanceStore
  private let build: BuildInfo
  private let portalAuth: PortalAuthSource
  private let appState = AppStateStore()
  private var subscriptions: Set<AnyCancellable> = []

  init(bundle: Bundle, defaults: UserDefaults) throws {
    let buildValues = bundle.infoDictionary ?? [:]
    let launch = LaunchOptions(defaults: defaults)
    let masker = Masker()
    let build = try BuildInfo.read(from: bundle)
    let log = LogStore(folder: .applicationSupportDirectory.appendingPathComponent("Logs"), masker: masker)

    let settings = AppSettings(store: defaults, launch: launch, firstLaunch: AppOptions(buildValues: buildValues))
    let configuration = { AppConfig(environment: $0, backupMode: $1, buildValues: buildValues) }
    let portalAuth = PortalAuthSource {
      let options = settings.options
      let config = configuration(options.environment, options.backupMode)
      return PortalAuthSetup(config: config.clientAuth, apiHost: config.hosts.api, isAccountAbstracted: options.isAccountAbstracted)
    }
    let clientAuth = ClientAuthAPI(source: portalAuth) { [connection] in connection.window }
    let session = SessionStore(
      settings: settings,
      connection: connection,
      storage: KeychainSignInStorage(defaults: defaults),
      portalAuth: clientAuth,
      masker: masker,
      log: log,
      config: configuration,
      backend: { DemoBackendClient(baseURL: $0.demoBackendURL, apiKey: $0.demoBackendKey) }
    )
    let config = { [appState] in
      ConfigSnapshot(
        options: settings.options,
        signIn: appState.state.account.rawValue,
        isAccountAbstracted: appState.state.isAccountAbstracted,
        user: session.signIn.map { masker.mask($0.name, in: "username") },
        build: build,
        device: .current
      )
    }
    let cipherTexts = CipherTextStore { [weak session] in
      guard let signIn = session?.signIn else { throw NotSignedIn() }
      let config = configuration(signIn.environment, signIn.backupMode)
      return CipherTextStore.Account(
        exchangeUserID: signIn.exchangeUserID,
        backupMode: signIn.backupMode,
        backend: DemoBackendClient(baseURL: config.demoBackendURL, apiKey: config.demoBackendKey)
      )
    }
    reviews = ActionReviews { settings.options.confirmRealFunds }
    let approvals = SigningApprovals { settings.options.askBeforeSigning }
    connection.onSigningRequest = { await approvals.isApproved($0) }
    self.approvals = approvals
    let browser = DappBrowserAPI(connection: connection)
    web = WebFlowViewModel(browser: browser) { UIApplication.shared.open($0) }
    let qa = QATools(
      cipherTexts: cipherTexts,
      approvals: approvals,
      portals: SeparatePortalAPI { @MainActor in configuration(settings.options.environment, settings.options.backupMode).hosts },
      history: BenchmarkHistory(store: defaults),
      settings: { @MainActor [appState] in
        let options = settings.options
        return [
          options.environment.title, "\(options.backupMode.title) backups",
          appState.state.isAccountAbstracted ? "smart account" : "normal account", "SDK options: \(options.enabledSDKOptions)"
        ].joined(separator: ", ")
      },
      signUp: { @MainActor in
        let config = configuration(settings.options.environment, settings.options.backupMode)
        let backend = DemoBackendClient(baseURL: config.demoBackendURL, apiKey: config.demoBackendKey)
        let user = try await backend.signUp(username: "benchmark-ios-\(UUID().uuidString.prefix(8).lowercased())", isAccountAbstracted: false)
        masker.add(secret: user.clientApiKey)
        return user
      }
    )
    self.settings = settings
    self.session = session
    self.portalAuth = portalAuth
    self.log = log
    self.config = config
    self.build = build
    self.launch = launch
    balances = BalanceStore(assets: AssetsAPI(connection: connection), log: log)
    activity = ActivityLog(log: log)
    let spec = try ExampleSpec(bundle: bundle)
    self.spec = spec
    runner = UseCaseRunner(
      useCases: Self.useCases(connection, server: cipherTexts, sdkOptions: SDKOptionsInUse(
        options: { @MainActor in settings.options },
        lines: { @MainActor [connection] in
          await log.entries().filter { $0.source == .sdk && $0.date >= connection.connectedAt }.map(\.message.hidden)
        }
      ), zeroXKey: configuration(.production, .portalManaged).zeroXKey, memory: ActionMemory(store: defaults), faucet: FaucetMemory(store: defaults),
      testNetworks: Set(spec.networks.filter(\.isTestnet).map(\.id)), reviews: reviews, pages: SafariPages { [connection] in connection.window }) + clientAuthUseCases(
        auth: clientAuth, flow: portalSignIn, accounts: session, wallet: WalletAPI(connection: connection),
        redirectURL: { configuration(settings.options.environment, settings.options.backupMode).clientAuth.redirectUrl },
        openBrowser: { await UIApplication.shared.open($0) }
      ) + qaUseCases(connection, qa) + [BrowseDapp(browser: browser, pages: web)],
      journal: RunJournal(folder: .applicationSupportDirectory.appendingPathComponent("Runs")),
      masker: masker,
      log: log,
      appState: { [appState] in appState.state },
      config: config
    )
    suites = SuiteRunner(
      catalog: spec.catalog,
      runner: runner,
      session: session,
      appState: appState,
      history: SuiteHistory(folder: .applicationSupportDirectory.appendingPathComponent("Suites")),
      inputs: { [runner] in
        try spec.defaultInputs(
          for: $0, environment: settings.options.environment, username: session.signIn?.name, earlier: runner.earlierResult
        )
      },
      config: config,
      log: log
    )

    hideKeys(masker, buildValues)
    settings.$options.map(\.logLevel).removeDuplicates()
      .sink { SDKLogs.send(to: log, upTo: $0) }
      .store(in: &subscriptions)
    // A phone that locks itself would interrupt a suite.
    suites.$isRunning.removeDuplicates()
      .sink { UIApplication.shared.isIdleTimerDisabled = $0 }
      .store(in: &subscriptions)
    activity.start(settings: settings, router: router, session: session, connection: connection, build: build)
    followSession(masker)
    start(launch)
  }

  /// Every use case that needs a signed-in user. The catalog says where each one appears.
  static func useCases(
    _ connection: PortalConnection, server: CipherTextStoring & EjectPermitting, sdkOptions: SDKOptionsInUse, zeroXKey: String?,
    memory: ActionMemory, faucet: FaucetMemory, testNetworks: Set<String>, reviews: ActionReviews, pages: PartnerPages
  ) -> [UseCase] {
    let wallet = WalletAPI(connection: connection)
    let signing = SigningAPI(connection: connection)
    let assets = AssetsAPI(connection: connection)
    let transactions = TransactionsAPI(connection: connection)
    let provider = ProviderAPI(connection: connection)
    return [
      CreateWallet(wallet: wallet),
      CreateSolanaWallet(wallet: wallet),
      ReadWalletState(wallet: wallet),
      DeleteKeychain(wallet: wallet),
      ReceiveTestnet(assets: assets, memory: faucet),
      FundWallet(id: "send.fundWallet", assets: assets, transactions: transactions, memory: faucet),
      FundWallet(id: "yield.fundWallet", assets: assets, transactions: transactions, memory: faucet),
      ReturnFunds(
        assets: assets, transactions: transactions, gas: GasAPI(connection: connection), memory: faucet, testNetworks: testNetworks
      ),
      SendAsset(id: "send.asset", assets: assets, transactions: transactions),
      SendAsset(id: "send.solana", assets: assets, transactions: transactions),
      SendAsset(id: "send.bitcoin", assets: assets, transactions: transactions),
      SendEVMTransaction(transactions: transactions),
      GetTransactionDetails(transactions: transactions),
      RPCBatch(provider: provider),
      EthHelpers(provider: provider),
      PersonalSign(signing: signing),
      EthSign(signing: signing),
      SignTypedData(signing: signing),
      RawSign(signing: signing),
      SignTransaction(signing: signing),
      SignUserOperation(signing: signing)
    ]
      + portalAPIUseCases(assets: assets, transactions: transactions, wallet: wallet)
      + backupUseCases(connection, server: server, signing: signing)
      + accountTypeUseCases(accounts: AccountTypeAPI(connection: connection), transactions: transactions)
      + [SponsorMatrix(gas: GasAPI(connection: connection), transactions: transactions)]
      + delegationUseCases(DelegationsAPI(connection: connection), transactions)
      + hypernativeUseCases(HypernativeAPI(connection: connection))
      + blockaidUseCases(BlockaidAPI(connection: connection))
      + yieldUseCases(YieldAPI(connection: connection), transactions)
      + lifiUseCases(LifiAPI(connection: connection), transactions)
      + zeroXUseCases(ZeroXAPI(connection: connection, apiKey: zeroXKey), transactions)
      + perpsUseCases(PerpsAPI(connection: connection), memory: memory, reviews: reviews)
      + borrowUseCases(BorrowAPI(connection: connection), memory: memory, reviews: reviews)
      + noahUseCases(NoahAPI(connection: connection), pages: pages)
      + meldUseCases(MeldAPI(connection: connection), pages: pages)
      + aggUseCases(AggAPI(connection: connection))
      + [sdkOptions]
      + Drill.all
  }

  /// The SDK's requests to the demo backend and to 0x carry their keys, so no log line may show them.
  private func hideKeys(_ masker: Masker, _ buildValues: [String: Any]) {
    masker.add(secret: AppConfig(environment: .production, backupMode: .portalManaged, buildValues: buildValues).zeroXKey ?? "")
    for environment in PortalEnvironment.allCases {
      for backupMode in BackupMode.allCases {
        masker.add(secret: AppConfig(environment: environment, backupMode: backupMode, buildValues: buildValues).demoBackendKey ?? "")
      }
    }
  }

  private func followSession(_ masker: Masker) {
    // Another environment or backup mode can have no keys for signing in with Portal.
    Publishers.CombineLatest3(session.$signIn, connection.$wallet, settings.$options)
      .map { [portalAuth] signIn, wallet, _ in
        AppState(
          account: signIn.map { $0.isPortalUser ? .clientAuth : .demoUser } ?? .none,
          isLoading: signIn != nil && !wallet.isLoaded,
          walletProblem: wallet.problem.map { masker.mask($0.displayMessage).hidden },
          isAccountAbstracted: wallet.isAccountAbstracted,
          hasWallet: !wallet.addresses.isEmpty,
          isWalletOnDevice: wallet.isOnDevice,
          backupMethods: wallet.backupMethods,
          isFirebaseSetUp: FirebaseAccount.isSetUp,
          isClientAuthSetUp: portalAuth.isSetUp
        )
      }
      .assign(to: &appState.$state)

    session.$signIn.map { $0?.name }.removeDuplicates()
      .sink { [balances, approvals] _ in
        balances.clear()
        approvals.rejectAll()
      }
      .store(in: &subscriptions)

    connection.onSessionInvalidated = { [session, router] in
      session.signOut()
      router.show(.signIn)
    }
  }

  private func start(_ launch: LaunchOptions) {
    if launch.shouldSignOut { session.signOut() }
    try? session.restore()
    router.show(session.signIn == nil ? .signIn : .home)
    guard session.signIn == nil else { return openScreen(of: launch) }
    Task {
      if launch.shouldSignOut {
        await session.forgetSavedSession()
      } else {
        await session.restorePortalUser()
      }
      if session.signIn != nil { router.show(.home) }
      openScreen(of: launch)
    }
  }

  private func openScreen(of launch: LaunchOptions) {
    guard let name = launch.screenToOpen else { return }
    if name == "logs" {
      router.isShowingLogs = true
    } else if let route = Route(screen: name) ?? spec.catalog.entry(name).map({ .useCase($0.id) }) {
      router.show(.home)
      router.open(route)
    }
  }

  /// A link opened the app. Only the ones of a sign-in with Portal are for the app itself.
  func open(_ link: URL) {
    let scheme = redirectScheme(of: portalAuth.redirectURL)
    guard let scheme, link.scheme?.lowercased() == scheme, !portalSignIn.receive(link.absoluteString) else { return }
    // Nothing waits for it, so it starts a sign-in of its own.
    guard let entry = spec.catalog.entry("clientAuth.completeRedirect") else { return }
    _ = runner.start(entry, inputs: ["redirectUrl": link.absoluteString])
    router.show(session.signIn == nil ? .signIn : .home)
    router.open(.clientAuth)
  }
}

// MARK: - View models

extension AppDependencies {
  func signIn() -> SignInViewModel {
    SignInViewModel(session: session, router: router, log: log)
  }

  func clientAuth() -> ClientAuthViewModel {
    let entries = spec.catalog.entries(in: "clientAuth")
    let group = Catalog.Group(id: "clientAuth", title: "Client Auth", screen: .clientAuth)
    return ClientAuthViewModel(
      list: FeatureGroupViewModel(group: group, entries: entries, appState: appState, runner: runner, router: router),
      entries: entries, flow: portalSignIn, appState: appState, runner: runner, router: router
    )
  }

  func logs() -> LogsViewModel {
    let title = { [spec] (run: RunRecord) in spec.catalog.entry(run.useCaseID)?.title ?? run.useCaseID }
    return LogsViewModel(store: log, visibility: visibility, config: config, runner: runner, title: title, router: router)
  }

  func home() -> HomeViewModel {
    HomeViewModel(
      catalog: spec.catalog, network: spec.networks[0], appState: appState, wallet: connection, balances: balances,
      session: session, router: router
    )
  }

  func wallet() -> WalletViewModel {
    WalletViewModel(
      networks: spec.networks, appState: appState, wallet: connection, balances: balances, session: session, router: router
    )
  }

  func networkName(_ id: String) -> String {
    spec.networks.first { $0.id == id }?.name ?? id
  }

  func settingsScreen() -> SettingsViewModel {
    SettingsViewModel(settings: settings, session: session, appState: appState, runner: runner, router: router, build: build)
  }

  func group(_ id: String) -> FeatureGroupViewModel? {
    spec.catalog.group(id).map {
      FeatureGroupViewModel(group: $0, entries: spec.catalog.entries(in: id), appState: appState, runner: runner, router: router)
    }
  }

  func run(_ id: UUID) -> RunDetailViewModel? {
    guard let record = runner.record(id), let entry = spec.catalog.entry(record.useCaseID) else { return nil }
    return RunDetailViewModel(record: record, entry: entry, networks: spec.networks, router: router, log: log)
  }

  func rerun(_ id: UUID) -> UseCaseViewModel? {
    runner.record(id).flatMap { useCase($0.useCaseID, inputs: $0.inputs) }
  }

  func sanity() -> SanityViewModel {
    SanityViewModel(suites: suites, appState: appState, router: router)
  }

  func suiteRun(_ id: UUID) -> SuiteRunViewModel? {
    suites.runs.first { $0.id == id }.map { SuiteRunViewModel(run: $0, suites: suites, runner: runner, router: router) }
  }

  /// `changes` replace the default inputs.
  func useCase(_ id: String, inputs changes: [String: String] = [:]) -> UseCaseViewModel? {
    guard let entry = spec.catalog.entry(id) else { return nil }
    var defaults = (try? spec.defaultInputs(
      for: entry, environment: settings.options.environment, username: session.signIn?.name, earlier: runner.earlierResult
    )) ?? [:]
    // The runner can pass more than this use case asks for.
    if id == launch.screenToOpen { defaults.merge(launch.inputs.filter { defaults[$0.key] != nil }) { $1 } }
    return UseCaseViewModel(
      entry: entry,
      groupTitle: spec.catalog.group(entry.group)?.title ?? "",
      networks: spec.networks,
      inputs: defaults.merging(changes) { $1 },
      appState: appState,
      runner: runner,
      router: router,
      log: log,
      balances: balances,
      asksBeforeSpending: { [settings] in settings.options.confirmRealFunds }
    )
  }

  /// The same screen with presets, and with a review before anything is signed.
  func actionBuilder(_ useCase: UseCaseViewModel) -> ActionBuilderViewModel {
    let perps = PerpsPresets(perps: PerpsAPI(connection: connection))
    let borrow = BorrowPresets(borrow: BorrowAPI(connection: connection))
    let presets: [String: ([String: String]) async throws -> [ActionPreset]] = [
      "perps.anyAction": { try await perps.load(at: $0["provider"] ?? "") },
      "borrow.anyAction": { try await borrow.load(at: BorrowPlace(integrationID: $0["integration"] ?? "", chainID: $0["network"] ?? "")) }
    ]
    return ActionBuilderViewModel(useCase: useCase, reviews: reviews, presets: presets[useCase.entry.id])
  }
}
