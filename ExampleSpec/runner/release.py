# Created by Ahmed Ragab
"""The check before a release: every suite in order, on production and with a release build.

    python3 ExampleSpec/runner/sanity.py release --platform ios

    --only               some of the steps, like: --only full lifecycle
    --spend-real-funds   adds the Mainnet suite
    --lifecycle-device   the device whose app the Lifecycle suite may delete. clean-<platform>-lifecycle by default
    --previous-app, --before-redesign, --other-app, --other-device
                         what the Lifecycle suite needs. See: sanity.py lifecycle --help

The reports go to sanity-runs/releases/<version>/, and the next check compares itself with them. With
--environment staging or --build debug it's a rehearsal, and goes to sanity-runs/rehearsals/. Read
<platform>.md there first: it has each step with its result, and the steps that a person does. A step
that fails doesn't stop the others, except the first two: without them the rest can't be trusted.
"""

import json
import sys
from argparse import Namespace
from pathlib import Path

import builds
import doctor
import lifecycle
import maestro
import releases
import sanity
from devices import REPO, DeviceError, find_device

# Besides the newest system. Smoke runs on these too.
OLDER = {"ios": ["clean-ios-16", "clean-ios-18"], "android": ["clean-android-13"]}
RESULTS = {0: "Passed", 1: "Failed", 2: "Not run"}
BY_HAND = {
    "ios": ["Assisted on a real iPhone: open Sanity in the app, run Assisted, and share its report."],
    "android": [
        "Assisted on a real phone: open Sanity in the app, run Assisted, and share its report.",
        "Smoke on Android 6: open Sanity in the app and run Smoke. Maestro needs Android 7.",
    ],
}


def steps(options):
    """What the check runs, by name: a title, and what returns an exit code and the folder of a report."""

    def changed(**changes):
        return Namespace(**{**vars(options), "only": [], "spend_real_funds": False, **changes})

    # The options are read when a step runs, because the app is built after this.
    def suite(name, **changes):
        return lambda: sanity.run_suite(changed(suite=name, **changes))

    found = {
        "doctor": ("What the check depends on", lambda: (doctor.check(options), None)),
        "selftest": ("The report shows failures", suite("selftest")),
        "full": ("Full, with backups at Portal", suite("full", backup_mode="portal")),
        "backups": ("The backup journeys, with your own backups", suite("full", backup_mode="self", only=["B1", "B2", "B3", "B4"])),
        "assisted": ("Assisted, with you at the device", suite("assisted")),
        "lifecycle": ("Lifecycle", lambda: lifecycle.run(changed(device=options.lifecycle_device))),
    }
    if options.spend_real_funds:
        found["mainnet"] = ("Mainnet, with real funds", suite("mainnet", spend_real_funds=True))
    for device in OLDER[options.platform]:
        found[device] = (f"Smoke on {device}", suite("smoke", device=device))
    return found


def main(arguments):
    parser = sanity.argument_parser(__doc__)
    parser.set_defaults(environment="production", build="release")
    parser.add_argument("--only", nargs="+", default=[])
    parser.add_argument("--spend-real-funds", action="store_true")
    parser.add_argument("--lifecycle-device")
    lifecycle.add_arguments(parser)
    options = parser.parse_args(arguments)
    options.lifecycle_device = options.lifecycle_device or lifecycle.own_device(options.platform)
    found = steps(options)
    if unknown := set(options.only) - found.keys():
        parser.error(f"--only: there is no {', '.join(sorted(unknown))}. The steps are {', '.join(found)}")
    try:
        # One build for every step, so all of them test the same app.
        options.app = options.app or find_device(options).build(options)
    except (DeviceError, builds.BuildError) as error:
        print(error)
        return 2

    kept, version, results = releases.folder(options), None, []
    for name, (title, run) in found.items():
        if options.only and name not in options.only:
            continue
        print(f"\n=== {title}")
        try:
            code, folder = run()
        except (DeviceError, builds.BuildError, maestro.MaestroError) as error:
            print(error)
            results.append((title, 2, str(error).splitlines()[0]))
            continue
        report = ""
        if folder:
            version = version or version_in(folder)
            report = f"[Report]({releases.keep(folder, version, options.platform, name, kept).name}/report.md)"
        results.append((title, code, report))
        if code and name in ("doctor", "selftest"):
            print("Fix this first. The other steps depend on it")
            break
    file = kept / (version or "unknown") / f"{options.platform}.md"
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_text(summary(version, options, results))
    print(f"\n{file.relative_to(REPO) if file.is_relative_to(REPO) else file}")
    return max((code for _, code, _ in results), default=2)


def version_in(folder):
    app = json.loads((folder / "config.json").read_text())["app"]
    return app["build"]["sdkVersion"] if app else "unknown"


def summary(version, options, results):
    lines = [f"# Release check: {version or '?'} on {options.platform}", "", f"{options.environment}, {options.build} build", ""]
    lines += ["| Step | Result | |", "|---|---|---|"]
    lines += [f"| {title} | {RESULTS[code]} | {detail} |" for title, code, detail in results]
    lines += ["", "## By hand", "", *(f"- {step}" for step in BY_HAND[options.platform])]
    publish = f"python3 {Path(__file__).parent.parent.name}/runner/sanity.py --platform {options.platform} --suite smoke"
    lines += [f"- After publishing: `{publish} --environment production --build release --sdk {version or '<version>'}`"]
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
