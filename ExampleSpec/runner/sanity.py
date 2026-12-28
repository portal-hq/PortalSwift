#!/usr/bin/env python3
# Created by Ahmed Ragab
"""Runs a suite in the real app, the way a tester would, and writes a report.

    python3 ExampleSpec/runner/sanity.py --suite quick

    --suite        smoke, quick, full, or selftest (four use cases that go wrong on purpose)
    --only         some use cases or groups of any suite, like: --only send api.getAssets.evm
    --platform     ios or android. By default the one whose app is in this repository
    --device       the simulator or emulator to use, by name. clean-ios or clean-android by default
    --environment  staging by default
    --backup-mode  portal (Portal keeps the encrypted backups) or self
    --app          an app that is already built. Without it, the app is built first
    --enclave, --presignatures, --no-pre-generated-wallet
                   change an SDK option. By default they are off, off and on, as in the app

Each run signs up its own users and leaves a folder in sanity-runs/ with report.md, report.json, the
app's log and the screenshots. Sensitive values are left out. The backup password is made up for each
run. Set SANITY_PASSWORD to choose it, for example to look at a wallet again later.

It needs Maestro (https://docs.maestro.dev), the simulator or emulator, and a network that the demo
backend accepts. Ends with 0 only if every case passed.
"""

import argparse
import os
import secrets
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

import generate_flows
import maestro
import report
from devices import DEVICES, OWN_PLATFORM, REPO, DeviceError, find_device
from spec import Spec

# How each drill must be reported.
DRILLS = {
    "qa.drill.brokenCall": ("failed", "Broken on purpose"),
    "qa.drill.wrongResult": ("failed", "Check failed"),
    "qa.drill.hang": ("failed", "Timed out"),
    "qa.drill.partnerDown": ("blocked", "Broken on purpose"),
}


def new_user(device):
    """A name that says where a test user came from."""
    return f"sanity-{device.platform}-{datetime.now():%m%d}-{secrets.token_hex(3)}"


def new_folder(device, what):
    """Has the device in its name, because two of them can start a run in the same second."""
    return REPO / "sanity-runs" / f"{datetime.now():%Y-%m-%d-%H%M%S}-{device.name.replace(' ', '-')}-{what}"


def on_or_off(value):
    return "on" if value else "off"


def flow_values(device, options, user, password, account="normal"):
    """What the flows read as ${NAME}."""
    return {
        "APP_ID": device.app_id,
        "ENVIRONMENT": options.environment,
        "BACKUP_MODE": options.backup_mode,
        "ACCOUNT_ABSTRACTION": on_or_off(account == "smart"),
        "ENCLAVE": on_or_off(options.enclave),
        "PRESIGNATURES": on_or_off(options.presignatures),
        "PRE_GENERATED_WALLET": on_or_off(options.pre_generated_wallet),
        "USERNAME": user,
        "PASSWORD": password,
    }


def run_part(part, spec, device, options, password, folder):
    """One user's part of a suite."""
    suite, only = options.suite, options.only
    user = new_user(device) if part.needs_user else ""
    print(f"{part.title}{f', as {user}' if user else ''}")
    values = flow_values(device, options, user, password, part.account)
    ids = [use_case["id"] for use_case in part.use_cases]
    if part.role:
        return [report.Case(id, part.title, "notRun", f"There is no {part.role} user. See TEST_USERS.md") for id in ids]
    menus = list(spec.groups()) if suite in ("quick", "full") and part.account == "normal" and not only else []
    if part.journey:
        flows = [f"journeys/{part.journey}.yaml"]
    else:
        flows = ["shared/sign-up.yaml"] if part.needs_user else []
        flows += [f"{use_case['group']}/{use_case['id']}.yaml" for use_case in part.use_cases]
        flows += [f"menus/{group}.yaml" for group in menus]

    started = now()
    with tempfile.TemporaryDirectory() as output:
        errors = maestro.run(device, [generate_flows.FLOWS / flow for flow in flows], values, Path(output), needed="sign-up")
        maestro.keep_pictures(Path(output), folder / "screenshots" / part.title.replace(" ", "-").replace(",", "").lower())

    records = device.runs(started)
    if part.journey:
        cases = report.judge_journey(ids, part.title, records, errors.get(f"journey-{part.journey}"))
    elif errors.get("sign-up"):
        reason = device.last_error(started) or errors["sign-up"]
        cases = [report.Case(id, part.title, "notRun", f"Sign-up failed: {reason}") for id in ids]
    else:
        cases = report.judge_alone(ids, part.title, records, errors)
        for menu in (f"menu-{group}" for group in menus):
            error = errors.get(menu, "The test didn't run")
            cases.append(report.Case(menu, "Menus", "failed" if error else "passed", error or ""))
    for case in cases:
        case.user = user
    return cases


def now():
    """In the format of the app's own files."""
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def facts(cases, device, seconds):
    """What was tested. All of it comes from the app, which saves its config with each run, so a
    setting that didn't take effect shows here."""
    config = next((case.record["config"] for case in cases if case.record), {})
    options = config.get("options", {})
    build = config.get("build", {})
    phone = config.get("device", {})
    commit = build.get("sdkCommit", "") + (", changed" if build.get("sdkHasUncommittedChanges") else "")
    return [
        ("Environment", options.get("environment", "?")),
        ("Backups", {"portal": "Portal-managed", "self": "Self-managed"}.get(options.get("backupMode"), "?")),
        ("Enclave", on_or_off(options.get("useEnclave"))),
        ("Presignatures", on_or_off(options.get("usePresignatures"))),
        ("Pre-generated wallet", on_or_off(options.get("usePreGeneratedWallet"))),
        ("SDK", f"{build.get('sdkVersion', '?')} ({commit}), branch {build.get('sdkBranch', '?')}"),
        ("App build", f"{build.get('appBuild', '?')}, {build.get('buildType', '?')}"),
        ("Device", f"{device.name}, {phone.get('model', '?')}, {device.system} {phone.get('osVersion', '?')}"),
        ("Device ID", device.id),
        ("Duration", f"{int(seconds // 60)} min {int(seconds % 60)} s"),
    ]


def drills_are_right(cases):
    """True when every drill was reported as the failure it is."""
    wrong = [case for case in cases if not (case.outcome == DRILLS[case.id][0] and DRILLS[case.id][1] in case.reason)]
    for case in wrong:
        print(f"{case.id} should be {DRILLS[case.id][0]}, but the report says {case.outcome}: {case.reason}")
    return not wrong and {case.id for case in cases} == set(DRILLS)


def argument_parser(description):
    """The options that every script which drives the app has."""
    parser = argparse.ArgumentParser(description=description, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--platform", choices=list(DEVICES), default=OWN_PLATFORM)
    parser.add_argument("--device")
    parser.add_argument("--environment", choices=["staging", "production"], default="staging")
    parser.add_argument("--backup-mode", choices=["portal", "self"], default="portal")
    parser.add_argument("--app", type=Path)
    parser.add_argument("--enclave", action=argparse.BooleanOptionalAction, default=False)
    parser.add_argument("--presignatures", action=argparse.BooleanOptionalAction, default=False)
    parser.add_argument("--pre-generated-wallet", action=argparse.BooleanOptionalAction, default=True)
    return parser


def main():
    parser = argument_parser(__doc__)
    parser.add_argument("--suite", choices=["smoke", "quick", "full", "selftest"], default="full")
    parser.add_argument("--only", nargs="+", default=[])
    options = parser.parse_args()

    spec = Spec()
    known = spec.use_cases.keys() | spec.groups().keys() | {journey["id"] for journey in spec.catalog["journeys"]}
    if unknown := set(options.only) - known:
        parser.error(f"--only: the catalog has no {', '.join(sorted(unknown))}")
    problems = spec.problems() or [f"flows/{path} is out of date. Run generate_flows.py" for path in generate_flows.outdated(spec)]
    if problems:
        print("\n".join(problems))
        return 2

    began, started = time.time(), now()
    password = os.environ.get("SANITY_PASSWORD") or secrets.token_urlsafe(16)
    try:
        device = find_device(options)
        folder = new_folder(device, options.suite)
        print(f"Installing the app on {device.name}" if options.app else f"Building the app for {device.name}", flush=True)
        device.install(options.app)
        cases = []
        for part in spec.parts(options.suite, options.platform, options.only):
            cases += run_part(part, spec, device, options, password, folder)
        title = f"Sanity: {options.suite.capitalize()} on {device.system}"
        report.write(folder, title, cases, facts(cases, device, time.time() - began), device.log(started))
        device.copy_crash_reports(began, folder)
    except (DeviceError, maestro.MaestroError) as error:
        print(error)
        return 2

    print(f"\n{report.summary(cases)}")
    for case in cases:
        if case.outcome != "passed":
            print(f"  {report.TITLES[case.outcome]}: {case.id}. {case.reason}")
    print(f"Report: {folder.relative_to(REPO)}/report.md")
    if options.suite == "selftest":
        return 0 if drills_are_right(cases) else 1
    return 0 if all(case.outcome == "passed" for case in cases) else 1


if __name__ == "__main__":
    sys.exit(main())
