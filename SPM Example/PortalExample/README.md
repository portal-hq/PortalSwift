# Portal Example

An iOS app that shows how to use the Portal SDK, and that tests it. Each thing the SDK can do is one small use case, and you can run it, read its result and open the code behind it.

- [Where the SDK code is](#where-the-sdk-code-is)
- [One use case from tap to result](#one-use-case-from-tap-to-result)
- [Run the app](#run-the-app)
- [Add a use case](#add-a-use-case)
- [Test the whole app](#test-the-whole-app)
- [Give the app to someone](#give-the-app-to-someone)

## Where the SDK code is

Everything that calls Portal is in `PortalSDK/`, one file for each feature. These files have no UI, no logging and no formatting, so you can copy from them. The lines to copy are between a `docs:start` and a `docs:end` comment.

| File | What it shows |
|---|---|
| `PortalSDK/PortalConnection.swift` | Creating the `Portal` object, with its options |
| `PortalSDK/WalletAPI.swift` | Creating a wallet, reading its state, removing it from the device |
| `PortalSDK/SigningAPI.swift` | Signing messages, typed data, hashes, transactions and user operations |
| `PortalSDK/BackupAPI.swift` | Backing up and recovering, with every backup method |
| `PortalSDK/EjectAPI.swift` | Taking the private keys out of Portal |
| `PortalSDK/ClientAuthAPI.swift` | Signing in with Portal: magic link, Google, Apple and the second factor |
| `PortalSDK/AssetsAPI.swift` | Balances, tokens, NFTs and the testnet faucet |
| `PortalSDK/TransactionsAPI.swift` | Sending tokens, building and sending transactions, checking them first, and looking them up |
| `PortalSDK/ProviderAPI.swift` | Calling a network's node through Portal |
| `PortalSDK/AccountTypeAPI.swift` | Smart accounts, and the upgrade to EIP-7702 |
| `PortalSDK/GasAPI.swift` | Transactions with the gas paid for the user |
| `PortalSDK/DelegationsAPI.swift` | Letting someone else move a token, on EVM networks and Solana |
| `PortalSDK/HypernativeAPI.swift` | Security scans with Hypernative |
| `PortalSDK/BlockaidAPI.swift` | Security scans with Blockaid |
| `PortalSDK/YieldAPI.swift` | Earning with Yield.xyz |
| `PortalSDK/PerpsAPI.swift` | Perpetual futures with Yield.xyz |
| `PortalSDK/BorrowAPI.swift` | Borrowing with Yield.xyz |
| `PortalSDK/LifiAPI.swift` | Swaps and bridges with LiFi |
| `PortalSDK/ZeroXAPI.swift` | Swaps with 0x |
| `PortalSDK/NoahAPI.swift` | Paying in and out with Noah |
| `PortalSDK/MeldAPI.swift` | Buying crypto with Meld |
| `PortalSDK/AggAPI.swift` | Prediction markets with Agg |
| `PortalSDK/DappBrowserAPI.swift` | Opening a dApp that can use the wallet |
| `PortalSDK/SeparatePortalAPI.swift` | A second `Portal` object, for errors such as a wrong API key |
| `PortalSDK/SDKLogs.swift` | Receiving the SDK's log lines |

`DemoBackend/DemoBackendClient.swift` stands in for your own server, which creates a Portal client for each user and gives your app its key. `Auth/FirebaseAccount.swift` is the Firebase account that a Firebase backup needs.

In the app, every use case names its SDK call and its source file at the bottom of the screen.

## One use case from tap to result

This is "Personal sign". The others work the same way.

1. **The catalog describes it.** `ExampleSpec/catalog.json` has an entry with the ID `signing.personalSign`: its title, what it needs, its inputs, and the checks on its result.
2. **One screen shows it.** `Screens/UseCase/UseCaseScreen.swift` shows any use case in the catalog, and `Screens/UseCase/UseCaseViewModel.swift` holds the screen's state. Signing in with Portal, and building a Perps or Borrow action, have a screen of their own on top.
3. **The runner runs it.** `Core/UseCaseRunner.swift` checks that a user is signed in and has a wallet, sets a time limit, and decides if the result passes.
4. **The use case does the work.** `UseCases/Signing/PersonalSign.swift` signs the message, then asks the network who signed it.
5. **The SDK is called.** `PortalSDK/SigningAPI.swift` has the call itself.

```
Screen  →  View model  →  Use case, run by Core  →  PortalSDK/  →  Portal SDK
```

Each layer knows only the next one, through a small protocol, so each can be tested alone. `App/AppDependencies.swift` creates every object once, at launch.

| Folder | What is in it |
|---|---|
| `App/` | Launch, settings, the session, and moving between screens |
| `Screens/` | One folder for each screen, with its view and its view model |
| `UseCases/` | One small type for each use case |
| `Core/` | Runs a use case, checks its result and records it |
| `PortalSDK/` | The calls to the SDK |
| `Auth/` | What signing in with Portal and with Firebase keeps while it goes on |
| `DemoBackend/` | The demo server's client |
| `DesignSystem/` | Colors, fonts, and components such as buttons and rows |
| `Logging/` | The log you see in the app |
| `Sanity/` | Runs many use cases in a row and reports on them |

## Run the app

You need Xcode 16 or later. Open `SPM Example.xcodeproj`, pick the **Portal Example** scheme, and run it on a simulator or an iPhone with iOS 16 or later.

The project needs two files that aren't in this repository, `Secrets.xcconfig` and `GoogleService-Info.plist`. They hold the keys of Portal's demo backend, so today only Portal can run the app as it is. The code in `PortalSDK/` doesn't depend on them.

On the first screen, choose a name and tap **Sign up**, or tap **Skip for now** to look around without an account.

- **Logs** opens from the top of every screen, also on an iPhone without a debugger. Keys, passwords and user names are hidden until you turn on "Show sensitive data", on the screen and in shared files.
- **Launch arguments** set an option for one launch, such as `-pe.environment staging` or `-pe.open signing.personalSign`. `App/LaunchOptions.swift` has them all.

## Add a use case

1. Add an entry to `ExampleSpec/catalog.json`. The format is in `ExampleSpec/catalog.schema.json`.
2. Add the SDK call to a file in `PortalSDK/`, and to the protocol at the end of that file.
3. Add a type to `UseCases/` that calls it and returns the result. `UseCases/Wallet/CreateWallet.swift` is the shortest example. If it takes more than one step, wrap each in `run.step`, as in `UseCases/Backup/BackUpWallet.swift`.
4. Add it to the list in `App/AppDependencies.swift`.
5. Save a sample of its result in `ExampleSpec/samples/`, named after its ID. A test tries the checks on it, so a misspelled field is found before anyone runs the app.
6. Run `python3 ExampleSpec/runner/generate_flows.py`, which writes its UI test.

You don't write a screen. The unit tests fail if an entry has no code, no sample, or belongs to no suite.

## Test the whole app

**In the app:** open **Sanity** from Home, pick a suite and start it. It signs up its own users and shows a report that you can share. This works on any iPhone, without a Mac.

**From a Mac:** this drives the app on a simulator the way a tester would, and writes a report with pictures.

```bash
python3 ExampleSpec/runner/sanity.py --suite smoke
```

| Suite | What it does |
|---|---|
| `smoke` | Creates a wallet, signs, backs up, deletes the wallet from the device, recovers it, signs again, and sends. Then one scan and one quote |
| `quick` | Runs every use case that costs nothing, each on its own, and opens every menu |
| `full` | All of `quick`, plus sending, and the journeys: backup and recovery in every mix of settings, delegations, Yield, Noah, Meld and Agg |
| `assisted` | Backups with iCloud, Google Drive and passkeys, the sign-ins, and pages of partners. It waits for you before each |
| `mainnet` | Trades with real funds. It starts only with `--spend-real-funds`, as a user that you prepare. See `ExampleSpec/TEST_USERS.md` |
| `selftest` | Runs four use cases that go wrong on purpose, and checks that the report says so |

It needs [Maestro](https://docs.maestro.dev), a simulator called `clean-ios`, and a network that the demo backend accepts. `ExampleSpec/runner/sanity.py` explains its other options with `--help`, and `ExampleSpec/runner/tour.py` takes a picture of every screen in light and dark.

Each run leaves a folder in `sanity-runs/`. Read its `report.md` first: it has every failure with its last log lines and its picture.

Two commands put it together:

- `sanity.py lifecycle` checks that a wallet survives an update, a reinstall, and a move to the other platform.
- `sanity.py release` runs all of this in order, on production and with a release build.

With Claude Code, `/sanity quick ios` runs a suite and explains what failed.

Two more scripts only look, and never fail:

- `python3 ExampleSpec/runner/coverage.py` lists the SDK's public methods that have no use case yet.
- `python3 ExampleSpec/runner/compare.py <iOS run> <Android run>` lists the fields that a result has on one platform only.

**Unit tests:** run the tests of the **Portal Example** scheme in Xcode. The tests of the scripts run with `python3 -m unittest discover ExampleSpec/runner/tests`.

## Give the app to someone

With TestFlight, nobody needs a cable or Xcode:

1. Check out the SDK version you want to test. The app has the SDK of this repository in it.
2. In Xcode, pick the **Portal Example** scheme and **Any iOS Device**, then choose **Product > Archive**.
3. In the Organizer, choose **Distribute App > TestFlight**. There is no version to raise: the version is the SDK's, and the build number is the date and the time.
4. Add the testers in App Store Connect.

They pick the environment on the first screen. **Sanity** on Home runs a suite and shares its report.
