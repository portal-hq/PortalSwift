# Changelog

All notable changes to this project will be documented in this file.
Possible Types of changes include:

- Added
- Changed
- Deprecated
- Removed
- Fixed
- Security
- Improved
- Upgraded

## Unreleased

### Added

- Passkey PRF backup (`BackupMethods.PasskeyPrf`, iOS 18.4+): back up with a secret derived from a passkey, and recover with the same passkey on iOS, React Native, or web.
    - Register `PasskeyPrfStorage(relyingParty:)` with `portal.registerBackupMethod(.PasskeyPrf, withStorage:)`. The app needs the relying party's domain in its `webcredentials` Associated Domains.
    - `portal.setPasskeyPrfUser(_:)` names the passkey the first backup creates.
    - Passkey failures throw `PortalPasskeyPrfError`; branch on its `reason`.
- `backupWalletWithResult(_:usingProgressCallback:)` backs up the wallet and also returns the backup share pair IDs, for apps that store the cipher text themselves.
- New `MpcError` cases: `backupCompletionNotConfirmed`, `backupSharePairNotActive`, and `unableToDeriveBackupSharePairId`.
- Blockaid, Hypernative, Yield.xyz, Noah, Meld, and 0x responses include the fields those providers now return, such as `gasEstimation`, `tokens`, `outputTokenBalance`, and `feeConfig`.
- The `BlockaidValidateTrxRes` that `evaluateTransaction` returns exposes its `validation` and `simulation` fields, including `error` and `description` when a simulation fails.
- When a Blockaid address scan returns feature IDs instead of feature objects, they are in `featureIds` and `features` is `nil`.

### Changed

- `BackupMethods` gains `PasskeyPrf`. If you switch exhaustively over `BackupMethods`, add it.
- **Breaking:** `MpcError` has three new cases (see Added), so exhaustive `switch` statements over it need updating.
- Backup, recovery, and ejection read the client from Portal first, and throw if it can't be read. With Portal-Managed Backups, `backupWallet` can throw `MpcError.backupCompletionNotConfirmed` after Portal stored the cipher text.
- With Self-Managed Backups, calling a backup's `storageCallback` throws `MpcError.walletModificationAlreadyInProgress` while a wallet is being generated, backed up, recovered, or ejected, or another `storageCallback` is running, as backup and recovery already do.
- Client Auth: a session saved by this version is not restored after the app is deleted and installed again, so `restoreSession()` returns `nil` and the reinstalled app starts signed out. Sessions saved by earlier versions are kept when the app is updated.
    - The SDK records the install in Application Support/PortalSwift; deleting that folder signs the user out on the next launch.
- Ejecting a wallet throws `MpcError.walletModificationAlreadyInProgress` while a wallet is being generated, backed up, or recovered, and those operations throw it while an eject runs.
- `PasskeyStorageError` gains `noPresentationAnchor`, and `PasskeyAuthError` gains `MissingAttestationObject` and `UnableToEncodeCredential`. If you switch exhaustively over them, add the new cases.
- `.Passkey` backup, recovery, and eject check the presentation anchor when they start, not when the passkey prompt appears, so set it with `portal.setPasskeyAuthenticationAnchor(_:)` before calling them.
- **Breaking:** `YieldXyzError` gains `invalidUnsignedTransaction`, so exhaustive `switch` statements over it need updating.
- **Breaking:** Some integration response properties are now optional or have a wider type, to match what the providers return.
    - Blockaid: validation feature `entity` is `AnyCodable?`; URL-scan `maliciousScore` and attack `score` and `threshold` are `Double?`; asset diff `assetType` is optional; and `exposures`, EVM simulation and Solana account-summary `totalUsdExposure`, Solana `errorDetails`, Solana delegation and ownership diffs, and token attack-type `features` hold `AnyCodable` values.
    - Hypernative: EVM and EIP-712 trace `value` is a `ScanTraceValue`, with the exact amount in `valueExact`; Solana trace `status` is a `ScanSolanaTraceStatus`; trace `extraInfo` holds `AnyCodable` values; EVM and Solana parsed-action `decimalValue` is `Double?`, with the exact amount in `decimalValueExact`; EVM and EIP-712 approval `tokenId` is a `ScanTraceValue?`; and NFT and token `chain`, and NFT `evmChainId`, are optional.
    - Yield.xyz: opportunity `outputToken`, `tags`, and `arguments.enter` and `.exit` are optional; argument field `default` is `AnyCodable?`; balance token `address`, `decimals`, and `network` are optional; and balances `errors` is `[YieldXyzBalanceError]`.
    - Noah: `NoahFormNextStepType` accepts any step type, so a `switch` over it needs a `default`, and `init(rawValue:)` no longer returns an optional; payout condition `destinationAddress` is optional.
    - Meld: service-provider customer `customerId` is optional.
    - 0x: quote `transaction`, and its `to` and `data`, are optional, and `getQuote` returns a quote without them when `liquidityAvailable` is `false`; `ZeroXZeroExFeeDetail` is removed and `fees.zeroExFee` is a `ZeroXFeeDetail`; and sources `zid` is optional.

### Removed

- **Breaking:** Portal Connect is removed because its backend (`connect.portalhq.io`) shuts down on 2026-11-30. Apps that use any of the APIs below no longer compile and need to drop those calls.
    - `PortalConnect` and `Portal.createPortalConnectInstance(webSocketServer:)`.
    - The `connect:` parameter of `PortalProvider.request(...)`, `updateChain(newChainId:)`, and `setChainId(value:)`, and of the matching `PortalProviderProtocol` requirements. Calls that passed `connect: nil` only need the argument removed.
    - The Portal Connect events `Events.PortalConnectChainChanged`, `Events.PortalConnectSigningRequested`, `Events.ConnectError`, `Events.PortalDappSessionRequested`, `Events.PortalDappSessionApproved`, and `Events.PortalDappSessionRejected`. A listener registered with one of their raw strings, such as `portal.on(event: "portalConnect_chainChanged")`, still compiles but never fires.
    - The Portal Connect WebSocket message types (`ConnectData`, `ConnectError`, `SessionRequestData`, and the related types) and their `MockConstants` fixtures.
- **Breaking:** The Starscream dependency, which only Portal Connect used. Apps that `import Starscream` without declaring it themselves need to add it to their own dependencies.

### Fixed

- `.Passkey` backup, recovery, and eject no longer hang when no presentation anchor is set. They throw `PasskeyStorageError.noPresentationAnchor`, and later wallet operations no longer fail with `MpcError.walletModificationAlreadyInProgress`.
- With presignatures on, when Portal refuses a send's fallback sign over its idempotency key, the thrown `PortalMpcError` keeps the rejection's `id` and its `message` now also says how the presignature attempt ended, which was previously only logged.
- Hypernative scans with large parsed-action amounts or NFT token IDs no longer fail to decode.
- Yield.xyz `deposit` and `withdraw` keep a transaction `value` that Yield.xyz sends as a number. They check every EVM transaction before signing the first, and throw `YieldXyzError.invalidUnsignedTransaction` when a `value` or `data` can't be signed as sent.

### Improved

- A client with a backup made by a method this SDK version doesn't know yet still loads; that method is reported as `.Unknown`.
- Running a backup again keeps the previous backup recoverable until the new backup completes, with Google Drive, iCloud, local storage, Passkey, Passkey PRF, Firebase, and Password. With Self-Managed Backups, keep the previous cipher text until `storageCallback` succeeds.
    - Google Drive and iCloud keep the previous backup's key next to the new one, and recovery reads the key of the active backup.
    - With Self-Managed Backups, `storageCallback` completes exactly this backup and confirms Portal lists it as the active backup. Calling it again is safe. With Portal-Managed Backups, the backup is complete when `backupWallet` returns, and `storageCallback` returns right away.
- `.Passkey` backup, recovery, and eject only offer the passkeys Portal has on record for the user, instead of any passkey the device has for the domain. If the device has none of them, no passkey sheet appears and the call fails with `ASAuthorizationError.canceled`, the same error as when the user closes the sheet.
- When Yield.xyz sends a transaction's `unsignedTransaction` as an object, it arrives as that object's JSON text.

## 8.2.0 - 2026-11-23

### Added

- Yield.xyz Perps: trade perpetual futures on venues such as Hyperliquid through the new `portal.perps.yieldxyz` namespace.
    - Market and account data, such as `getMarkets(params:)` and `getPositions(params:)`.
    - `executeAction(params:options:)` creates, signs, and submits an action, such as opening or closing a position, in one call.
- Arbitrum One (`eip155:42161`) in the default `rpcConfig`.
- Yield.xyz Borrow: supply, borrow, repay, and withdraw on lending markets such as Morpho Blue and Aave through the new `portal.borrow.yieldxyz` namespace.
    - Market and position data, such as `getMarkets(params:)` and `getPositions(params:)`.
    - `executeAction(params:options:)` creates, signs, and submits a lending action in one call.
- Agg prediction markets: browse and trade prediction markets on venues such as Polymarket, Kalshi, and Limitless through the new `portal.predictionMarkets.agg` namespace.
    - `connect(chainId:)` links the Portal wallet to an Agg account.
    - `deposit(params:)`, `buy(params:)`, `sell(params:)`, `placeLimitOrder(params:)`, `redeemAll(params:)`, and `withdraw(params:)` cover the common flows.
    - Paper mode (`mode: .paper`) for simulated trading.
- Meld: buy crypto with fiat through Meld's ramp providers, such as Transak, with the new `portal.ramps.meld` namespace.
    - `getRetailQuote(request:)` compares provider quotes, and `createRetailWidget(request:)` returns Meld's hosted purchase widget.
- Client Auth: let the user confirm a magic link's email address before signing in.
    - `portalAuth.parseRedirect(_:)` reads an incoming redirect.
    - `portalAuth.getMagicLinkDetails(_:)` returns the email the link signs in to, and `portalAuth.confirmMagicLink(_:)` completes the sign-in.
    - `portalAuth.completeOAuthLogin(_:)` completes a Google or Apple sign-in redirect.

### Changed

- **Breaking:** Completing a Google or Apple sign-in throws the new `PortalAuthError.oauthFlowNotStarted` when the sign-in was not started in this app within the last 15 minutes.
- **Breaking:** `clearPersistedSession()` also cancels a Google or Apple sign-in in progress.
- `PortalAuthError` gains `grantRejected` and `oauthFlowNotStarted`, and `PortalProtocol` and `PortalApiProtocol` gain the new namespaces. If you switch exhaustively over `PortalAuthError`, or conform to either protocol yourself, add them.

### Deprecated

- `portalAuth.handleRedirect(_:)`, to be removed in the next major version. Use `parseRedirect(_:)`, then `confirmMagicLink(_:)` or `completeOAuthLogin(_:)`.

## 8.1.0 - 2026-10-08

### Added

- XRP Ledger (XRPL), Stellar, and Tron addresses, derived from the client's existing wallets (no new wallet is created).
    - `portal.addresses` and `portal.getAddresses()` include `.xrpl`, `.stellar`, and `.tron` when available.
    - `portal.getAddress(_:)` supports `xrpl:`, `stellar:`, and `tron:` chain IDs, for example `"xrpl:0"`, `"stellar:pubnet"`, and `"tron:mainnet"`.
    - The wallet-status helpers (`availableRecoveryMethods`, `doesWalletExist`, `isWalletBackedUp`, `isWalletOnDevice`, `getBackupShares`) accept these chain IDs.
    - New `PortalNamespace.xrpl` case. If you switch exhaustively over `PortalNamespace`, add a case for it.
    - Signing on these chains is not supported yet; signing requests fail with `PortalProviderError.unsupportedRequestMethod`.
- Bitcoin addresses through `portal.getAddress(_:)`, using the same P2WPKH chain IDs `sendAsset` accepts: `bip122:000000000019d6689c085ae165831e93-p2wpkh` (mainnet) and `bip122:000000000933ea01ad0ee984209779ba-p2wpkh` (testnet).
- Idempotency keys for transaction broadcasts, so retrying after a timeout cannot send the same transaction twice.
    - Create a key with `generateIdempotencyKey()` and pass it as `idempotencyKey` in `RequestOptions` to `portal.request(...)` for `eth_sendTransaction`, `sol_signAndSendTransaction`, or `sol_signAndConfirmTransaction`, or in `SendAssetParams` to `portal.sendAsset(...)` on EVM and Solana.
    - Reuse a key only to retry the identical request. Portal remembers a key for at least 24 hours; after that a retry is treated as a new request, so check the chain before retrying an older operation.
    - A repeated request is rejected with a `PortalMpcError`; detect it with `isIdempotencyRejection` or `isIdempotencyKeyReused`. An invalid key, or a key on `eth_sendRawTransaction` or `sol_sendTransaction`, throws `PortalIdempotencyError`; on other methods the key is ignored.
    - Custom signers receive the key by implementing the new `PortalSignerProtocol.sign(...idempotencyKey:token:)` overload. Existing signers keep working, but their requests are not protected until they implement it.

### Changed

- `portal.addresses` and `portal.getAddresses()` only contain namespaces that have an address. Reading a missing namespace by subscript still returns `nil`.
- `portal.address` returns `nil` instead of `""` when there is no EVM address.
- `portal.getAddress(_:)` returns `nil` for a non-EVM chain ID when the client has no address for that namespace.

### Improved

- `portal.availableRecoveryMethods()` returns each backup method once, even when several wallets use the same method.
- `signatureApprovalMemo` is now included on raw sign requests that use presignatures (`usePresignatures`) or the MPC Enclave API (`useEnclaveMPCApi`), and reaches `PRE_SIGN_V1` webhooks.
- Signing errors from the MPC Enclave API keep the server's error `id` and message, so they can be matched by `id`.
- More reliable address storage on iOS 17 and earlier.
- Updated the bundled MPC binary to MPC 4.0.128.

## 8.0.0 - 2026-09-24

### Added

- Portal Client Auth: sign end users in through the SDK with Google, Apple, or an email magic link, with optional TOTP. `PortalAuth` resolves a `PortalSession` that is passed to `Portal` as `credentials`, in place of a Client API Key. Existing Client API Key integrations keep working.
    - `PortalAuth(authEnvironmentId:redirectUrl:)`, plus optional `apiHost`, `magicLink`, and `isAccountAbstracted`. `redirectUrl` must be allow-listed for your auth environment and match the URL scheme (or Universal Link) your app registers
    - `portalAuth.signInWithGoogle()` and `portalAuth.signInWithApple()` — run the whole flow in an `ASWebAuthenticationSession` and return the `AuthResult`, so your app never opens a URL or handles a redirect. Call `setAuthPresentationAnchor(_:)` first; requires a custom-scheme `redirectUrl`. Set `prefersEphemeralWebBrowserSession = true` to let the user pick a different Google or Apple account after signing out
    - `portalAuth.loginWithGoogle()` and `portalAuth.loginWithApple()` — return an `authorizeUrl` for your app to open, when you want to own the sign-in UI
    - `portalAuth.sendMagicLink(_:)` — emails the user a sign-in link; requires `magicLink: MagicLinkConfig(fromEmail:templateId:)` at init
    - `portalAuth.handleRedirect(_:)` — completes the `loginWith…` and magic-link flows from your deep-link handler (`String` or `URL`). Returns an `AuthResult` (`.authenticated` or `.totpRequired`), or `nil` for URLs that are not its own. Keep one long-lived `PortalAuth` instance so a redirect delivered twice resolves to the same result
    - `portalAuth.verifyTotp(_:userJwt:)` — completes a flow that returned `.totpRequired`
    - `TotpRequiredResult.totpSecret`, `TotpRequiredResult.qrCodeImage(scale:)`, and `portalTotpQrCodeImage(otpAuthUrl:scale:)` — render the TOTP enrolment QR code in your own UI
    - `portalAuth.getMethods()` — the auth methods enabled for your auth environment
    - `portalAuth.restoreSession()` — the session persisted by an earlier sign-in, or `nil`
    - `portalAuth.clearPersistedSession()` — clears a stored session when no `Portal` instance is available

  On success, pass the session straight through: `try Portal(credentials: result.session)`. Sessions persist across app restarts, so a returning user can be signed in with `restoreSession()` instead of a fresh login.

- `portal.clearSession()` — signs the end user out locally, dropping the credential and the persisted session. Does nothing on a `Portal` built from a Client API Key. Construct a new `Portal` after the next sign-in.
- `portal.onSessionInvalidated(_:)` — runs your listener once, on the main actor, when the session is no longer valid and the end user has to sign in again. Returns a `PortalSessionInvalidationHandle`; call `cancel()` to unsubscribe. Not fired by `clearSession()`, and never for a `Portal` built from a Client API Key. Subscribing after the session was already invalidated still fires once, so a late subscriber does not miss the sign-out. Capture `self` weakly in the listener.
- `portal.credentials` — the `PortalCredentials` this instance authenticates with; read the current token with `try portal.credentials.getToken()`.
- `PortalCredentials` — implement `getToken()` and `invalidate()` to supply credentials from your own backend, as an alternative to a Client API Key or a `PortalSession`. Implementations must be thread-safe.
- `PortalAuthError`, `PortalAuthSignInError` (`closed`, `unavailable`, `signInInProgress`, `callbackIncomplete`), and `PortalCredentialError` (`unavailable`, `providerFailure`, `sessionInvalidated`, `invalidApiKey`), for handling sign-in and session failures. If you switch exhaustively over SDK errors, add cases for them.

### Changed

- `PortalSignerProtocol.sign` gains a `token:` overload that receives the credential resolved for that signature. Existing conformers keep compiling and authenticating as before; a custom signer used with Client Auth should implement the `token:` overload.
- `Portal` now validates its Client API Key at init and throws `PortalCredentialError.invalidApiKey` for an empty key.

### Deprecated

- `Portal.apiKey`, `PasskeyStorage.apiKey`, `FirebaseStorage.apiKey`, and the `apiKey:` initializers of `PortalApi`, the integration APIs, `PortalProvider`, `PortalMpc`, `PortalConnect`, and `PortalMpcSigner` — read the credential through `try credentials.getToken()`, or inject a `PortalCredentials`. `Portal.apiKey` is an empty string when the instance was constructed with `credentials`.

### Improved

- Session-aware flows: Li.Fi trades, Yield.xyz deposits and withdrawals, `PortalConnect`, and background presignature refills stop as soon as the session is invalidated, so the sign-out is reported promptly through `onSessionInvalidated`.
- `PortalConnect` reconnects with exponential backoff (5 attempts, 500 ms to 8 s) when the connection drops or the proxy is unreachable, ending with `ConnectError(code: 500)` if it cannot recover. `disconnect()`, `close()`, and a new `connect(_:)` cancel a pending reconnect. An authentication failure on the WebSocket now reports `ConnectError(code: 401)` and is not retried.

## 7.4.0 - 2026-09-01
- Changed Google Drive backup to request only the OAuth scopes your configured `GDriveBackupOption` actually needs, so users see a smaller Google consent screen when enabling Google Drive backup.
    - `.appDataFolder` now requests only the hidden app-data scope (`https://www.googleapis.com/auth/drive.appdata`) — one consent checkbox instead of two.
    - `.gdriveFolder(folderName:)` now requests only the user-visible files scope (`https://www.googleapis.com/auth/drive.file`).
    - `.appDataFolderWithFallback` still requests both scopes, since it reads from both locations.
    - Configurations that never set a backup option continue to request both scopes.
    - Existing users are not re-prompted — their previously granted scopes already cover the narrower request.
- Fixed Google Drive backup and recovery permanently failing authentication after Google revoked or expired the stored sign-in. The SDK now detects the dead session, clears it, and automatically falls back to a fresh interactive sign-in. Previously only reinstalling the app recovered. Transient network and server errors do not clear the session.
- Fixed a race in the Google sign-in flow where Drive scopes were requested in a separate prompt after sign-in had already returned, so the first Drive call could run before the user finished consenting. Scopes are now requested in the sign-in sheet itself, and the flow waits for the user's answer.
- Fixed silently restored Google sessions never re-checking their granted scopes. If your configured backup option needs scopes the restored session lacks (for example after switching backup options), the SDK now prompts the signed-in user for the missing consent instead of failing.
- Added `portal.gDriveSignOut()` to clear the stored Google session so the next backup or recovery runs a fresh sign-in. It only requires `setGDriveConfiguration`; no presenting view is needed.
- Added `GoogleAuthError.scopesNotGranted(missing:)`, thrown by `GDriveStorage.signIn()` when the user declines a required Drive scope on Google's consent screen. If you switch exhaustively over `GoogleAuthError`, add a case for it.


## 7.3.0 - 2026-07-21
- Added Noah on/off-ramp integration for fiat payins, payouts, and KYC via the new `portal.ramps` namespace.
    - Added `portal.ramps.noah.initiateKyc`
    - Added `portal.ramps.noah.initiatePayin` and `portal.ramps.noah.simulatePayin`
    - Added `portal.ramps.noah.getPaymentMethods`
    - Added `portal.ramps.noah.getPayoutCountries`, `portal.ramps.noah.getPayoutChannels`, and `portal.ramps.noah.getPayoutChannelForm`
    - Added `portal.ramps.noah.getPayoutQuote` and `portal.ramps.noah.initiatePayout`
- Added high-level Li.Fi swap methods for one-call cross-chain bridging.
    - Added `portal.trading.lifi.tradeAsset` — fetches routes and, for each step, signs, submits, waits for on-chain confirmation, and polls Li.Fi status until the transfer completes.
    - Added `portal.trading.lifi.pollStatus` to poll a transfer's status until it is done, with an optional progress callback and polling controlled by `LifiPollStatusOptions`.
- Added high-level Yield.xyz deposit and withdraw methods.
    - Added `portal.yield.yieldxyz.deposit` and `portal.yield.yieldxyz.withdraw`, which resolve the yield, build the transactions, then sign, submit, and confirm each step for you.
    - Added `portal.yield.yieldxyz.getValidators` (and the convenience `portal.yield.getValidators`) for native-staking validators.
    - Target a yield by explicit `yieldId` or by chain and token, and track progress and tune polling via `YieldSubmitOptions`.
    - Added the `lending` case to `YieldXyzSource`.
- Added high-level delegation methods that construct and broadcast a transaction in a single call.
    - Added `portal.delegations.approveAndSubmit`, `portal.delegations.revokeAndSubmit`, and `portal.delegations.transferAndSubmit`.
    - Added `portal.delegations.setSignAndSendTransaction` to override the default signer, or supply a per-call override and progress callback via `DelegationSubmitOptions`.
- Added pre-generated wallet support via the `FeatureFlags.usePreGeneratedWallet` flag.
    - When enabled, wallet generation draws from the pre-generated wallet pool, with automatic fallback to on-device generation on transient server errors.
- Added request tracing via an `X-Portal-Trace-Id` header attached to all client API requests for end-to-end request correlation.
    - Multi-step flows (such as `sendAsset`, MPC generate/backup/recover, and `upgradeTo7702`) share a single trace ID across their underlying calls.
    - Added an optional `traceId` parameter to `SendAssetParams` and `RequestOptions`; if omitted, one is generated automatically.
- Bumped `swift-nio` to 2.101.3, `swift-nio-http2` to 1.44.0, and `swift-nio-extras` to 1.34.3.

## 7.2.1 - 2026-05-20
- Fixed Hypernative `ScanAddressesResponse` decoding to align with the Hypernative API.
    - Made `totalIncomingUsd`, `policyId`, `timestamp`, and `flags` optional on `ScanAddressesItem`, and added `totalOutgoingUsd`.
    - Made `chain` and `events` optional on `ScanAddressesFlag`.
    - Made `exposurePortion` optional on `ScanAddressesExposure`, and added `direction` and `severity`.
    - Made `address` and `chain` optional on `ScanAddressesFlaggedInteraction`, and added `entityId`, `entityName`, and `severity`.
- Relaxed Codable strictness in Hypernative scan transaction response models to prevent decoding failures.
    - Made `from` and `to` optional on `ScanEip712Trace`.
    - Changed `funcId` on `ScanSolanaTrace` to a new `ScanSolanaFuncId` enum that accepts either a string or a byte array.
    - Changed `status` on `ScanEVMTrace` and `ScanEip712Trace` from `Int?` to `Bool?` to align with the Hypernative API.
- Removed the unused `modals` field from `BlockaidScanURLRawResponse`.

## 7.2.0 - 2026-03-27
- Added presignature support for faster signing via `FeatureFlags.usePresignatures`.
    - When enabled, the SDK pre-generates signatures in the background and uses them at signing time for reduced latency.
    - Added `maxPresignaturesPerCurve` parameter to the `Portal` initializer to control the presignature buffer size per curve (defaults to 3 for SECP256K1).
- Added Firebase BYO Auth as a backup storage method.
    - Added `BackupMethods.Firebase` enum case.
    - Added `FirebaseStorage` class — register via `portal.registerBackupMethod(.Firebase, withStorage: FirebaseStorage(getToken: { ... }))`.


## 7.1.0 - 2026-03-20
- Added `portal.getTransactionDetails(chain, signature)` for multi-chain transaction lookup via `GET /api/v3/clients/me/chains/{chain}/transactions/{signature}`.
    - Supports EVM transactions, EVM user operations, Solana, Bitcoin, Stellar, and Tron chains.

## 7.0.0 - 2026-03-14
- Added support for `eth_signUserOperation` method for Account Abstraction signing.
- Added `portal.evmAccountType.getAddresses()` method.
- Fixed the Transaction model for the `clients/me/transactions` API.

## 6.11.0 - 2026-02-27
- Added `portal.setLogLevel()` to configure the SDK log level.
    - Supported levels: `none`, `error`, `warn`, `info`, `debug` (each includes everything above it, defaults to `none`).
- Added public init to `LifiQuoteResponse`, `LifiRoutesResponse`, and `LifiStatusResponse` models.
- Fixed parsing issue in `ZeroXPriceResponse` and `ZeroXQuoteResponse`.

## 6.10.0 - 2026-02-17
- Added upgrade account to EIP-7702 functionality:
    - Added `portal.evmAccountType.getStatus`
    - Added `portal.evmAccountType.upgradeTo7702`

## 6.9.0 - 2026-02-09
- Added delegations integration for managing token approvals and delegated transfers:
    - Added `portal.delegations.approve`
    - Added `portal.delegations.revoke`
    - Added `portal.delegations.getStatus`
    - Added `portal.delegations.transferFrom`
- Fixed a race condition in the wallet modification operations guard.

## 6.8.0 - 2026-01-30
- Added Blockaid integration
    - Added `portal.security.blockaid.scanEVMTx`
    - Added `portal.security.blockaid.scanSolanaTx`
    - Added `portal.security.blockaid.scanAddress`
    - Added `portal.security.blockaid.scanTokens`
    - Added `portal.security.blockaid.scanURL`

## 6.7.0 - 2026-01-21
- Added Hypernative integration
    - Added `portal.security.hypernative.scanEVMTx`
    - Added `portal.security.hypernative.scanEip712Tx`
    - Added `portal.security.hypernative.scanSolanaTx`
    - Added `portal.security.hypernative.scanAddresses`
    - Added `portal.security.hypernative.scanNfts`
    - Added `portal.security.hypernative.scanTokens`
    - Added `portal.security.hypernative.scanURL`

## 6.6.0 - 2026-01-09
- Added 0x integration
    - Added `portal.trading.zeroX.getSources`
    - Added `portal.trading.zeroX.getQuote`
    - Added `portal.trading.zeroX.getPrice`
- Minor update to Yield.xyz type.
- Fixed an issue in `Portal.createWallet()` so it now throws a correct exception when using an unsupported version of MPC.

## 6.5.0 - 2025-12-18
- Added optional `sponsorGas` parameter to `portal.sendAsset` and `portal.request` to control gas sponsorship per transaction in Account Abstraction clients.
- Minor update to Yield.xyz type.

## 6.4.0 - 2025-11-28
- Added Li.Fi integration
    - Added `portal.trading.lifi.getQuote`
    - Added `portal.trading.lifi.getRoutes`
    - Added `portal.trading.lifi.getRouteStep`
    - Added `portal.trading.lifi.getStatus`

## 6.3.1 - 2025-11-11
- Fixed the `errSecDuplicateItem` error in keychain update.

## 6.3.0 - 2025-11-04
- Added `portal.yield`, `portal.yield.yieldxyz`, `portal.yield.yieldxyz.discover`, `portal.yield.yieldxyz.enter`, `portal.yield.yieldxyz.manage`, `portal.yield.yieldxyz.exit`, `portal.yield.yieldxyz.getBalances`, and `portal.yield.yieldxyz.getHistoricalActions`.
- Fixed an issue in the enclave sign and raw sign.

## 6.2.1 - 2025-09-04
- Minor updates to improve stability.

## 6.2.0 - 2025-09-02
- Added Bitcoin (p2wpkh) support to `portal.sendAsset`.

## 6.1.1 - 2025-08-19
- Added an optional `signatureApprovalMemo` parameter when signing to the functions `rawSign`, `sendAsset`, and `request`.

## 6.1.0 - 2025-06-05
- Added default web auth host to the function `setPasskeyConfiguration`.
- Added `PortalRequests.execute()` that receives a request object and decoding type, returning a concrete type.
- Deprecated `PortalSwaps.getQuote` with completion handler in favor of the async/await version `PortalSwaps.getQuote`.
- Deprecated `PortalSwaps.getSources` with completion handler in favor of the async/await version `PortalSwaps.getSources`.
- Fixed an issue in `Portal.isWalletOnDevice()` so it no longer throws an exception when there is no share stored in the keychain.

## 6.0.0 - 2025-04-25

- Fixed the build issue using Xcode 16.3
- Upgraded `googlesignin-ios` from version `7.1.0` to `8.0.0`
- Fixed `eject` solana wallet for portal managed backups.
- Deprecated `Portal.request(_:_:completion)` to use the `async/await` `Portal.request()` instead.
- Added `Portal.updateChainId()` that updates the currently active chain ID used by the provider.
- Deprecated ETH helper functions `ethEstimateGas`, `ethGasPrice`, `ethGetBalance`, `ethSendTransaction`, `ethSign`, `ethSignTransaction`, `ethSignTypedDataV3`, `ethSignTypedData`, and `personalSign` to use `Portal.request(_:withMethod:andParams:)` instead.

## 5.0.1 - 2025-03-19

- Added Raw Sign function `Portal.rawSign()`
- Deprecated `Portal.sendSol()` to use `Portal.sendAsset()` instead.
- Changed the `AssetsResponse` properties to be public.
- Improved the custom signature hook threading performance.
- Fixed Swift 6 threading warning.

## 5.0.0 - 2025-02-25

- Added MPC Enclave Sign Support.
- Added ReceiveTestnetAsset and sentAsset helper functions to `Portal` class.
- Added `PortalProtocol` to enable clients to mock our SDK for unit-testing.
- Changed `PortalWebView.WebViewControllerErrors` to `PortalWebView.PortalWebViewErrors` for a better naming convention.

## 4.2.1 - 2025-01-16

- Improved error codes throughout the sdk
- Deprecated `Portal.request()` with optional parameters and string method in favor of implementation with default parameters
- Added public properties to `BuildSolanaTransactionResponse` & `BuildEip115TransactionResponse` type
- Added Xcode documentation for Portal's public API functions

## 4.2.0 - 2024-12-05

- Add support for AppData folder backups with GDrive

## 4.1.0 - 2024-11-20

- Change `createWallet` to return non-optional eth and Solana addresses & recover wallet non-optional ETH address
- EIP-6963 Support in the Dapp Browser
- Add `wallet_getCapabilities` method to the provider
- Throw errors for `isWalletOnDevice` instead of returning false for errors

## 4.0.3 - 2024-11-1

- Add `portal.getRpcUrl(forChainId)`

## 4.0.2 - 2024-10-31

- Add `buildTransaction` methods for ETH & SOL
- Add `getNFTAssets` method to get NFT assets by `chainId`
- Add `getAssets` method to get assets by `chainId`
- Enhance the `errors` to have a proper `localizedDescription`
- Fix for the `GETTransactions` API response.

## 4.0.1 - 2024-10-16

- Fixes cross-SDK recovery

## 4.0.0 - 2024-09-16

- Breaking change to `PortalKeychain.metadata` to be instance member & thread-safe.
- Fixes the `Portal.isWalletBackedUp()` bug.
- Breaking change to handle the unauthorized session to throw `PortalRequestsError.unauthorized` instead of a generic error

## 3.2.3 - 2024-08-30

- PortalConnect Update
  - Adds `emitGetSessionRequest()` to Connect class.
  - Allows customers to retrieve previous session requests from dApps.
  - This is primarily meant to be used in conjunction with mobile deeplinking to properly respond to a session request.
  - Read more on [Swift](https://docs.portalhq.io/guides/native-ios/connect-with-walletconnect#retrieve-session-request) and [Kotlin](https://docs.portalhq.io/guides/native-android/connect-with-walletconnect#retrieve-session-request).
- Adds thread safe access to client
- Adds evaluate transaction function using evaluate endpoint
- Refer to the Portal API Documentation for more details
- Adds sol_getTransaction RPC request

## 3.2.2 - 2024-08-15

- Fix eject error handling
- Default rpc urls
- Webview made public

## 3.2.1 - 2024-08-05

- Hot-Fix: recovering bug after solana generate with no backup.

## 3.2.0 - 2024-07-31

- Solana migration support for pre-multi wallet sdk versions. (Android v3 and iOS v3.0.x) [docs](https://docs.portalhq.io/resources/multi-wallet-migration-guides)
- Solana Eject ([iOS docs](https://docs.portalhq.io/guides/ios/eject-a-wallet), [android docs](https://docs.portalhq.io/guides/android/eject-a-wallet))

## 3.1.12 - 2024-07-30

- Includes `chainId` on the payload provided to all `Provider.request()` approval hooks

## 3.1.11 - 2024-07-29

- Resolves issues with `featureFlag` propagation during backup and recovery

## 3.1.10 - 2024-07-26

- Resolves issues with `continuation.resume()` falling throught.

## 3.1.9 - 2024-07-26

- Resolves issues with feature flags being propagated in `PortalConnect` instances.

## 3.1.8 - 2024-07-22

- Resolves an issue with signing share lookup when upgrading from 3.0.x to 3.1.x

## 3.1.7 & 3.0.13 - 2024-07-11

- PortalConnect Update
  - Adds `emitGetSessionRequest()` to Connect class.
  - Allows customers to retrieve previous session requests from dApps.
  - This is primarily meant to be used in conjunction with mobile deeplinking to properly respond to a session request.
  - Read more on [Swift](https://docs.portalhq.io/guides/native-ios/connect-with-walletconnect#retrieve-session-request) and [Kotlin](https://docs.portalhq.io/guides/native-android/connect-with-walletconnect#retrieve-session-request).
- Tracking SDK version on requests to Portal

## 3.1.6 - 2024-06-18

- updated swiftformat rules
- Fixed crash while setting `self.events[event] = event`
- Added test case for PortalConnect.swift
- Created new class for EventBus unit test
- Removed apiKey constraint
- Added support for updating RPC URL on chain changed

## 3.1.5 & 3.0.12 - 2024-06-12 & 2024-06-18

- Resolves once listener bug
- Resolves disconnect event emit bug
- Adds check to params for requests
- apiKey is now a private variable
- Adds count check to params for requests

## 3.0.11 - 2024-06-12

- Resolves once listener bug
- Resolves disconnect event emit bug

## 3.1.4 - 2024-05-18

- Solana Support
  - Adds a helper sendSol function
  - Adds a createSolanaRequest function
  - Adds all of the Solana RPC methods to our Provider
  - Adds the following Solana signing methods
    - sol_signAndConfirmTransaction
    - sol_signAndSendTransaction
    - sol_signMessage
    - sol_signTransaction
  - Increase the min deployment version to iOS 15
  - Adds the solanaSwift library as a dependency

## 3.0.6 - 2024-04-11

- Adds support for development in Xcode 15.3

## 3.0.5 - 2024-03-08

- Removes portal.legacyRecover (deprecated).
- Removes WalletConnect v1 implementation (deprecated).

## 3.0.4 - 2024-03-07

- Fixes a bug that prompted users for permission to access the local network.

## 3.0.1 - 2024-02-17

- Added .getBackupShareMetadata() to get backup shares' details for a user.
- Added .getSigningShareMetadata() to get signing shares' details for a user.
- Configurable relying party for Passkeys
  - Set your own domain as the relying party for your passkeys!

## 3.0.0 - 2024-02-10

- Adds support for multi-backup.
- Updated staging domains for example app.

## 2.1.2 - 2024-02-02

- Support for client attestation when using the optimized: true feature flag
- Support for changing chains on a dApp in the WebView from the app Provider
  - This allows for the setChainId or updateChain functions in your app to also control the chain of a PortalWebView
- Addition of eject support to eject an MPC wallet's private key

## 2.1.1 - 2024-01-27

- Adds support for switching chains in the PortalWebView.
- Fixes a bug with transaction rejection.

## 2.1.0 - 2024-01-20

- Eject feature available via the portal.mpc.ejectPrivateKey function.
- Fixes bug with request approvals and rejections the PortalWebView .

## 2.0.18 - 2024-01-13

- Fixes auto-connect to Aave in the PortalWebView.
- Adds other PortalWebView improvements:
  - Adds support for opening new tabs in the same view.
  - Fixes a force unwrap bug.
  - Improves script inject point for more reliable auto-connect.
  - Removes session persistence between sessions by default, but can be configured to be enabled.

## 2.0.16 - 2024-01-04

- Passkey + Enclave Storage (Alpha)

## 2.0.15 - 2023-12-09

- Added convenience methods for ethGetBalance, ethEstimateGas, and ethGasPrice.
- Updated example apps to use the Sepolia chain instead of Goerli by default.

## 2.0.14 - 2023-12-01

- Support for page loading callbacks in WebView.

## 2.0.13 - 2023-11-18

- Adds support for setting a custom nonce to iOS.
- Makes the PortalWebView.webView and PortalWebView.webViewContentIsLoaded properties public in iOS.

## 2.0.12 - 2023-11-10

- Added auto-connect functionality for the following dApps in the mobile WebViews:
  - Aave (https://app.aave.com/)
  - Arbitrum Bridge (https://bridge.arbitrum.io/)
  - Compound Finance (https://app.compound.finance/?market=usdc-mainnet)
  - Convex Finance (https://www.convexfinance.com/stake)
  - MakerDAO (https://app.spark.fi/)
  - Optimism Gateway (https://app.optimism.io/bridge/deposit)
  - Rarible (https://rarible.com/)
  - RocketPool (https://stake.rocketpool.net/)
  - Uniswap (https://app.uniswap.org/#/swap)
  - summer.fi (https://summer.fi/)

## 2.0.11 - 2023-11-07

- Adds support for SPM directly in the PortalSwift repo
- Makes the PortalSwift repo public to work better with CI tools

## 2.0.10 - 2024-11-04

- Users can now create multiple signing shares across all of the Portal SDKs. For example, a user can create a wallet on an iOS device and continue using that wallet on your web app!
- Use portal.provisionWallet (or portal.recoverWallet) to enable your users to create multiple signing shares across all of the Portal SDKs. Read more here.
- Improved auto-connection for Native iOS WebView.

## 2.0.9 - 2023-10-27

- Enhanced portal.getTransactions to support optional arguments: limit, offset, order, and chainId.
  - Transactions from portal.getTransactions now include metadata.blockTimestamp and chainId. Read more here.
- Added support for allowanceTarget in Swap quotes.

## 2.0.8 - 2023-10-21

- Resolves issues with WalletConnect when dApps exclude requiredNamespaces fields in their session proposal.
- The alpha release of our Password/PIN Backups is now included.
- Improved memory management for WalletConnect WebSocket connections.

## 2.0.5 - 2023-09-30

- Optimization: Introduce an optional featureFlag into the Portal instance. Set optimized: true for a 10x speed boost for generate, backup, and recover!
- Correction: Changed eth_sendTransaction to eth_signTypedData.

## 2.0.4 - 2023-09-22

- Enhanced MPC & API call tracking.
- Refreshed binary.
- Created SPM package.

## 2.0.3 - 2023-09-15

- Added support for the following RPC methods:
  - eth_getBlockByNumber
  - eth_getBlockTransactionCountByHash
  - eth_getBlockTransactionCountByNumber
  - eth_getLogs
  - eth_getTransactionByBlockHashAndIndex
  - eth_getTransactionByBlockNumberAndIndex
  - eth_getBlockByHash
  - eth_getTransatctionByHash
  - eth_getUncleByBlockHashAndIndex
  - eth_newBlockFilter
  - eth_newFilter
  - eth_uninstallFilter
  - net_listening
  - web3_clientVersion
  - web3_sha3
- Fixed issue passing chainId from Portal Connect Server

## 1.1.10 - 2023-09-15

- Fixed issue passing chainId from Portal Connect Server.

## 2.0.2 - 2023-09-09

- Portal Connect
  - Adds a addChainsToProposal method. This will allow you to add all the chains in your gateway config to the proposal that you get from a dapp when you approve the connection. Docs for iOS and Android
  - Adds error codes. Docs

## 2.0.0 - 2023-09-02

- Recovery Update:
  - Breaking Change: The recover function now solely updates signing shares, returning the wallet address similar to generate.
  - Earlier versions updated both signing and backup shares, with potentially confusing error handling.
  - For those wanting the older method, use the new legacyRecover function.
- PortalConnect Enhancements:
  - Boosted reliability with a new ping interval and advanced reconnection logic.

## 1.1.8 - 2023-08-25

- Adds support for transaction simulation

## 1.1.7 - 2023-08-18

### Fixed

- Portal Connect typing issue for some dapps sending no optional namespaces.
- More errors delivered through the `portal_connectError` event.

### Changed

- Updated MPC binary.

## 1.1.6 - 2023-08-11

### Added

- Request using `portal.api.storedClientBackupShareKey` on `backup` and `recover` following successfully saving the client backup share encryption key to the user's backup method.
- Added unit tests for wallet safeguarding.
- Added e2e tests for the provider.

### Changed

- Updated MPC binary.

## 1.1.2 - 2023-06-11

### Fixed

- Multiple event listeners firing for a single `signingRequest`
  - Only firing event handlers for that specific request and removing handlers for events that have already been fired

## 1.0.1 - 2023-06-11

### Added

- Adds support for `connect.on('portal_dappSessionRequested', eventHandler)` event handlers to manage approval flows for Portal Connect sessions
- Adds support for `connect.on('portal_dappSessionRequestedV1', eventHandler)` event handlers to manage approval flows for Portal Connect sessions
- Adds support for `connect.emit('portal_dappSessionApproved', data)` event emitting to approve Portal Connect sessions
- Adds support for `connect.emit('portal_dappSessionRejected', data)` event emitting to reject Portal Connect sessions

### Fixed

- Improves support for delivery of signatures to dApps through Portal Connect
- Improves support for delivery of signing rejections to dApps through Portal Connect
- Improved stability support for WebSocket connections in Portal Connect, including automatic reconnection on timeouts and WebSocket failures

## 1.0.0 - 2023-06-09

### Added

- `portal.keychain.validateOperations`: Checks if you can write, read, and delete from keychain.
- validation checks for Keychain before running generate and recover.
- validation checks for the selected backup method before running backup and recover.
- `portal.api.storedClientBackupShare`.
- `portal.api.storedClientSigningShare`.
- wallet modification in-progress checks before running generate, backup, and recover.

### Changed

- Bump from v3 to v4 for default MPC version in classes.
- `portal.mpc.generate` & `portal.mpc.recover` use `portal.api.storedClientSigningShare` when keychain completes storage

### Removed

- `getAvailability` from icloud storage

## 0.2.4 - 2023-06-02

### Added

- Improved error messaging

### Security

- Internal mpc binary improvement

## 0.2.3 - 2023-05-26

### Added

- Extension to `portal.api`: `getNFT`, `getTransactions`, `getBalances`
- 0x Swap integration

### Fixed

- Missing error check

## 0.1.9 - 2023-04-21

### Added

- Progress callbacks for MPC operations
- Completion handler for keychain operations
- Webview signing on background thread
- Support for `signTypedData_v3` and `signTypedData_v4`

### Changed

- v3 of MPC server

### Fixed

- signing share being nil on backup MPC operation
- Blocking the webview UI when signing
