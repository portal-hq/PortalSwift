---
name: sanity
description: Runs the example app's sanity suites in the real app on a simulator or emulator, reads the report and explains each failure. Use it for "/sanity quick ios", "run the smoke tests", "test the example app", "check the app before the release", or a question about a report in sanity-runs/.
---

# Sanity

The runner drives the example app like a tester would and writes a report. Your part is to start the right run, read the report, and explain what went wrong.

The runner is `ExampleSpec/runner/sanity.py` in PortalSwift and `example-spec/runner/sanity.py` in portal-android. Below, `sanity.py` stands for that path. It needs Maestro, and a network that the demo backend accepts.

## Start a run

Take the suite and the platform from the request. If it names none, use `smoke` and the platform of this repository.

```sh
python3 sanity.py --platform ios --suite quick
python3 sanity.py --platform ios --suite full --only send backup.password.backup J3
```

| Suite | For | About |
|---|---|---|
| `smoke` | After a change | 3 minutes on iOS, 4 on Android |
| `quick` | Before a pull request. Costs nothing | 21 minutes on iOS, 33 on Android |
| `full` | Before a release | 65 minutes on iOS, 85 on Android |
| `assisted` | Passkeys, Google, Apple, magic links. It waits for a person at the device, so ask them to run it in their own terminal | |

- Run it in the background and wait until it ends. Don't start a second run on the same device.
- It builds the app first, with the SDK source of this repository. `--app <path>` takes an app that is already built, so make sure that it isn't older than the change you want to test.
- `--only` takes use cases, groups and journeys, separated by spaces. Most journeys, like `J3`, need `--suite full`. The runner adds what a new user needs first, like `wallet.create`, and counts it in the result.
- `--backup-mode self` tests a client that keeps its own backups. Noah and Meld need it on staging.
- Maestro can't drive Android 6, so on `clean-android-6` only the whole Smoke suite runs, from the app's own Sanity screen. Its report has no pictures.
- `sanity.py doctor` says what is missing when a run can't start. It takes about 3 minutes, because it installs the app and signs in the long-lived users.
- `sanity.py lifecycle` tests updates and reinstalls. `sanity.py release` runs everything before a release, on production. A part of it waits for a person, so ask them to run it in their own terminal.
- `--help` has the rest.

## Read the report

The last line of the output names the folder. `report.md` in it has every case that didn't pass, with its error, its last log lines and its picture. For more, read:

1. `log.jsonl`, the lines of that run. `run.id` of a line is the `id` of the record in `report.json`.
2. The picture in `screenshots/`.
3. The use case's `source` in `catalog.json`, then the SDK method that it calls. The path starts at `SPM Example/PortalExample/` on iOS and at `example/src/main/java/io/portal/android/example/` on Android.

| Outcome | Means |
|---|---|
| Failed | An SDK error, a wrong result, or a time-out |
| Crashed | The app closed. The crash report is in the folder |
| Blocked | A partner, a network or a rate limit was in the way |
| Flaky | A read that passed only on its second try |
| Not run | Something it needs is missing. The reason says what |

Only Passed counts as passed. Never call a run green because the rest was "only" blocked or not run.

## Explain it

For each case that didn't pass, say in a sentence or two what happened and whose problem it is: the SDK, the app, the test, the backend, a partner, or the setup. Say what you saw and what you only suppose. Several failures with one cause are one point.

- The report says `Faucet money that stayed`: a new user couldn't give back what it had left. It changes no result, but tell them, because the faucet runs dry.
- Everything fails at sign-in with `403 Forbidden`: this network isn't on the demo backend's list. It isn't a bug.
- Meld fails with `Meld integration is not enabled`: it's off for the default backup mode on staging. Run `--only meld --backup-mode self` to test it.
- A flow failed but the app has no record of the run: the test didn't reach the button. Look at the picture.
- Every case after the first failure of a journey is "Not run" on purpose.

Then run only what failed once more with `--only`, if that can tell you something. Don't repeat a run until it is green, and don't loosen a check in `catalog.json` to make it pass.

End with the numbers, the points above, and the path of the report.

## Never

- **Never start the Mainnet suite.** It spends real funds, and only a person starts it.
- Never print or copy `test-users.local.json`. It has the names and passwords of long-lived users.
- Never delete the app from a simulator or emulator, and never erase one. It can hold the only wallet of a long-lived user.
