# Test users

Most tests sign up a new user and forget it. A few need a user who has been there longer: one with a history, or one with money that the faucet doesn't give. This page says who they are and how to make them.

Their names and passwords are never in the repository or in the app. They are in two places:

- a password manager
- `ExampleSpec/test-users.local.json` on your Mac, which git ignores. [`test-users.example.json`](test-users.example.json) shows its format. The test runner reads it

## The roles

| Role | What it is for | What it needs |
|---|---|---|
| `read` | Reads that need a history: balances, NFTs, transactions and backup shares. It never sends anything after its setup | Some test coins and tokens, a few transactions, a password backup, and one NFT |
| `treasury` | Sends test money to the users of a run when the faucet can't. It never runs a test | What `TREASURY_SENDS` in `data/` lists, and a password backup |
| `noah` | Noah's payments | A finished identity check |
| `mainnet` | Trades with real funds. Its balance is the most a run can spend | What `MAINNET_FUNDS` in `data/` lists, and a password backup |

There is one of each for every platform, environment and backup mode, because the two backup modes use different servers, and a wallet belongs to one device. A test whose user is missing ends as "Not run", with the reason.

The users of a delegation, and smart accounts, are new ones in each run.

## Make a user

```sh
python3 ExampleSpec/runner/sanity.py users setup read --platform ios --backup-mode portal
```

It signs the user up, creates and backs up its wallet, asks the faucet for money, and writes the user and the device to `test-users.local.json`. Then copy the name and the password to the password manager. The same command later tops the user up. The faucet has a limit per day.

## The faucet's money goes back

Everybody shares the faucet, and it runs dry. A new user of a run gives back what it has left, without what the transfers cost, also when its test failed. The use case `send.returnFunds` does it: it reads from the faucet's own transfer where the money came from, and sends it there. It only ever sends on test networks. When money stays, the report has a line "Faucet money that stayed" with the reason, and no result changes.

The users on this page keep what they have. To give theirs back, sign in as the user in the app and run "Return test funds" there. It knows only what the faucet gave to this wallet on this device.

By hand:

| What | How |
|---|---|
| Bitcoin for the treasury | Send testnet BTC to its `bip122.testnet` address in `test-users.local.json`. Portal's faucet has none |
| An NFT for the read user | Send any NFT on Monad testnet to its `eip155` address |
| The Noah user | Make it with `users setup noah`. Then sign it in in the app and finish the identity check in Noah's sandbox once |
| The Mainnet user | Make it with `users setup mainnet`. Then send its `eip155` address what you're ready to spend |

## Spend real funds

Only the Mainnet suite does, and only when you ask for it:

```sh
python3 ExampleSpec/runner/sanity.py --suite mainnet --spend-real-funds
```

It signs in as the `mainnet` user and stops if that isn't the wallet in your file. Each journey reads the balance first and doesn't start when the wallet has less than it needs. After a failure nothing more is sent in that journey, so some money can stay at Borrow, Perps or Agg. The report shows the balances before and after. Nothing else in the runner can start these tests.

## Devices

The file also lists the devices, and each user names those that hold its wallet. The runner uses that list in two ways:

- When the wallet isn't on the device, it recovers it from the password backup first.
- **It never removes the app from a device that a user here depends on.** There is no option to change that. On a simulator, removing the keys of one app removes them for all users.

The names of the simulators and emulators are fixed:

| Device | For |
|---|---|
| `clean-ios`, `clean-android` | Every suite, and the long-lived users |
| `clean-ios-lifecycle`, `clean-android-lifecycle` | Lifecycle, which deletes the app. Never sign a long-lived user in there |
| `clean-ios-16`, `clean-ios-18`, `clean-android-6`, `clean-android-13` | Smoke on older systems, in the release check |

Maestro can't drive Android 6. There the runner starts Smoke on the app's own Sanity screen and reads the result from the app.

Make a simulator with `xcrun simctl create clean-ios-lifecycle 'iPhone 17'`. Make an emulator in Android Studio, with a **Google APIs** image without the Play Store.

On a phone, Settings shows the details of the device, ready to copy. Never write down its lock code.

## Before a long run

```sh
python3 ExampleSpec/runner/sanity.py doctor --platform ios
```

It checks the tools, the disk, the catalog and each user, and says what to do about anything that is missing.
