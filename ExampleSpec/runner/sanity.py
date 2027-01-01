#!/usr/bin/env python3
# Created by Ahmed Ragab
"""Runs a suite in the real app, the way a tester would, and writes a report.

    python3 ExampleSpec/runner/sanity.py --suite quick

    --suite        smoke, quick, full, assisted (waits for you when a passkey, Google or Apple needs
                   you), mainnet (spends real funds), or selftest (four use cases that go wrong on purpose)
    --spend-real-funds
                   starts the Mainnet suite, which refuses to run without it. See TEST_USERS.md
    --only         some use cases or groups of any suite, like: --only send api.getAssets.evm
    --platform     ios or android. By default the one whose app is in this repository
    --device       the simulator or emulator to use, by name. clean-ios or clean-android by default
    --environment  staging by default
    --backup-mode  portal (Portal keeps the encrypted backups) or self
    --app          an app that is already built. Without it, the app is built first
    --build        debug (the default) or release, which on Android also shrinks the code
    --sdk          local (the default), or a published version like 9.0.0
    --enclave, --presignatures, --no-pre-generated-wallet
                   change an SDK option. By default they are off, off and on, as in the app

    sanity.py users setup <role>   makes a long-lived test user, or tops it up. See TEST_USERS.md
    sanity.py doctor               checks what a run depends on
    sanity.py lifecycle            checks that a wallet survives an update, a reinstall and a move
    sanity.py release              runs all of it in order, before a release

Each run signs up its own users and leaves a folder in sanity-runs/. Read report.md first: it has each
failure with its last log lines and its picture. report.json and junit.xml are the same for programs,
and config.json says what the run was started with. Sensitive values are left out. The backup password is made up for each
run. Set SANITY_PASSWORD to choose it, for example to look at a wallet again later.

It needs Maestro (https://docs.maestro.dev), the simulator or emulator, and a network that the demo
backend accepts. Maestro can't drive Android 6. Smoke runs there from the app's own Sanity screen.
Ends with 0 only if every case passed.
"""

import argparse
import os
import secrets
import sys
import time
from datetime import datetime
from pathlib import Path

import builds
import faucet
import generate_flows
import mainnet
import maestro
import pairs
import person
import releases
import report
import sanity_screen
import treasury
from app_session import SIGN_IN, SIGN_UP, SKIP_SIGN_IN, START, AppSession, now, on_or_off
from devices import DEVICES, OWN_PLATFORM, REPO, DeviceError, find_device
from generate_flows import path_of
from spec import Spec
from test_users import TestUsers

# How each drill must be reported.
DRILLS = {
    "qa.drill.brokenCall": ("failed", "Broken on purpose"),
    "qa.drill.wrongResult": ("failed", "Check failed"),
    "qa.drill.hang": ("failed", "Timed out"),
    "qa.drill.partnerDown": ("blocked", "Broken on purpose"),
}
# How long to wait after a server said "too many requests".
SLOW_DOWN = 60
SUITES = ["smoke", "quick", "full", "assisted", "mainnet", "selftest"]


def new_user(device):
    """A name that says where a test user came from."""
    return f"sanity-{device.platform}-{datetime.now():%m%d}-{secrets.token_hex(3)}"


def new_folder(device, what):
    """Has the device in its name, because two of them can start a run in the same second."""
    return REPO / "sanity-runs" / f"{datetime.now():%Y-%m-%d-%H%M%S}-{device.name.replace(' ', '-')}-{what}"


def run_part(part, spec, device, options, password, folder, stayed):
    """One user's part of a suite. Adds to `stayed` why money of the faucet couldn't go back."""
    ids = [use_case["id"] for use_case in part.use_cases]
    pictures = folder / "screenshots" / report.folder_of(part.title)
    if part.account == "pair":
        names = {"owner": new_user(device), "delegate": new_user(device)}
        print(f"{part.title}, as {names['owner']} and its delegate {names['delegate']}")
        cases, problems = pairs.run(part, names, spec, device, options, password, pictures)
        stayed += [f"{part.title}: {problem}" for problem in problems]
        for case in cases:
            case.user = " and ".join(names.values())
        return cases
    if part.role:
        user = TestUsers().find(part.role, options.platform, options.environment, options.backup_mode)
        if user is None:
            print(part.title)
            return [report.Case(id, part.title, "notRun", f"There is no {part.role} user. See TEST_USERS.md") for id in ids]
        name, username, password = f"{part.role} user", user["username"], user["password"]
    else:
        name = username = new_user(device) if part.needs_user else ""
    print(f"{part.title}{f', as {name}' if name and not part.role else ''}")
    session = AppSession(device, options, username, password, part.account, pictures, part.settings)

    if part.journey:
        if reason := person.is_ready(part.use_cases):
            return [report.Case(id, part.title, "notRun", reason) for id in ids]
        result = session.run([f"journeys/{part.journey}.yaml"], **person.typed_values(part.use_cases))
        cases = report.judge_journey(ids, part.title, result.records, result.errors.get(f"journey-{part.journey}"))
    else:
        cases = run_alone(part, spec, session)
    for case in cases:
        case.user = name
    # A long-lived user keeps what it has.
    if not part.role and (problem := faucet.give_back(session, spec)):
        stayed.append(f"{part.title}: {problem}")
    return cases


def run_alone(part, spec, session):
    """The use cases of one user that don't need each other, and the menus once in each suite."""
    options, ids = session.options, [use_case["id"] for use_case in part.use_cases]
    menus = list(spec.groups()) if options.suite in ("quick", "full") and part.title == "Normal account" and not options.only else []
    start = SIGN_IN if part.role else SIGN_UP if part.needs_user else SKIP_SIGN_IN if part.needs_settings else None
    flows = [start] if start else []
    attended = [use_case for use_case in part.use_cases if use_case.get("person")]
    flows += [path_of(use_case) for use_case in part.use_cases if use_case not in attended] + [f"menus/{group}.yaml" for group in menus]
    records, errors, unfunded = [], {}, {}
    if sends := treasury.sends_for(part.use_cases, options.environment):
        # The user needs its addresses before anyone can send to them.
        records, errors, unfunded = fund_from_treasury(part.use_cases, sends, flows[:2], spec, session)
        flows = [SIGN_IN] + flows[2:]
        flows = [flow for flow in flows if flow not in {path_of(spec.use_cases[id]) for id in unfunded}]
    if not errors.get("sign-up"):
        result = session.run(flows)
        records, errors = records + result.records, errors | result.errors
    if error := next((errors[name] for name in START if errors.get(name)), None):
        return [report.Case(id, part.title, "notRun", f"Sign-in failed: {session.device.last_error(session.started) or error}") for id in ids]
    alone = {use_case["id"] for use_case in attended}
    cases = report.judge_alone([id for id in ids if id not in unfunded.keys() | alone], part.title, records, errors)
    cases = run_again(cases, spec, session)
    cases += [report.Case(id, part.title, "notRun", reason) for id, reason in unfunded.items()]
    cases += [case for use_case in attended for case in run_attended(use_case, part, session)]
    for menu in (f"menu-{group}" for group in menus):
        error = errors.get(menu, "The test didn't run")
        cases.append(report.Case(menu, "Menus", "failed" if error else "passed", error or ""))
    return cases


def run_attended(use_case, part, session):
    """A use case that a person has to help with. Each one waits for them by itself."""
    if reason := person.is_ready([use_case]):
        return [report.Case(use_case["id"], part.title, "notRun", reason)]
    result = session.run([path_of(use_case)], **person.typed_values([use_case]))
    return report.judge_alone([use_case["id"]], part.title, result.records, result.errors)


def run_again(cases, spec, session):
    """One more try for each read that didn't pass, because a network fails now and then. A case that
    changes something gets none, and a crash is never hidden."""
    again = [case for case in cases if case.outcome in ("failed", "blocked") and spec.use_cases[case.id]["risk"] == "read"]
    if not again or session.options.suite == "selftest":
        return cases
    print(f"Once more: {', '.join(case.id for case in again)}")
    if any("429" in case.reason for case in again):
        time.sleep(SLOW_DOWN)
    result = session.run([path_of(spec.use_cases[case.id]) for case in again])
    second = {case.id: case for case in report.judge_alone([case.id for case in again], again[0].part, result.records, result.errors)}
    return [report.judge_again(case, second[case.id]) if case in again else case for case in cases]


def fund_from_treasury(use_cases, sends, start, spec, session):
    """Creates the user of a part, and has the treasury send it what the faucet doesn't give. Returns
    what ran, and the use cases that can't run with the reason."""
    first = session.run([*start, path_of(spec.use_cases["wallet.state"])])
    if first.problem:
        return first.records, first.errors, {}
    addresses = first.value_of("wallet.state")["addresses"]
    problems = treasury.hand_over(sends, addresses, session.device, session.options, spec.use_cases)
    return first.records, first.errors, {
        use_case["id"]: reason for network, reason in problems.items() for use_case in use_cases if f"funds:{network}" in use_case["requires"]
    }


def facts(cases, device, seconds):
    """What was tested. All of it comes from the app, which saves its config with each run, so a
    setting that didn't take effect shows here."""
    configs = [case.record["config"] for case in cases if case.record] or [{}]
    config, options = configs[0], configs[0].get("options", {})

    def values_of(name):
        """`off`, or `off and on` when journeys set it for themselves."""
        return " and ".join(sorted({on_or_off(config.get("options", {}).get(name)) for config in configs}))

    build = config.get("build", {})
    phone = config.get("device", {})
    commit = build.get("sdkCommit", "") + (", changed" if build.get("sdkHasUncommittedChanges") else "")
    return [
        ("Environment", options.get("environment", "?")),
        ("Backups", {"portal": "Portal-managed", "self": "Self-managed"}.get(options.get("backupMode"), "?")),
        ("Enclave", values_of("useEnclave")),
        ("Presignatures", values_of("usePresignatures")),
        ("Pre-generated wallet", values_of("usePreGeneratedWallet")),
        ("SDK", f"{build.get('sdkVersion', '?')} ({commit}), branch {build.get('sdkBranch', '?')}"),
        ("App build", f"{build.get('appBuild', '?')}, {build.get('buildType', '?')}"),
        ("Device", f"{device.name}, {phone.get('model', '?')}, {device.system} {phone.get('osVersion', '?')}"),
        ("Device ID", device.id),
        ("Duration", f"{int(seconds // 60)} min {int(seconds % 60)} s"),
    ]


def config_of(cases, options):
    """What the run was started with, and the config that the app saved with its first case."""
    asked = {name: value for name, value in vars(options).items() if not isinstance(value, Path)}
    return {"options": asked, "app": next((case.record["config"] for case in cases if case.record), None)}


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
    parser.add_argument("--build", choices=["debug", "release"], default="debug")
    parser.add_argument("--sdk", default=builds.LOCAL)
    parser.add_argument("--enclave", action=argparse.BooleanOptionalAction, default=False)
    parser.add_argument("--presignatures", action=argparse.BooleanOptionalAction, default=False)
    parser.add_argument("--pre-generated-wallet", action=argparse.BooleanOptionalAction, default=True)
    return parser


def suite_parser():
    parser = argument_parser(__doc__)
    parser.add_argument("--suite", choices=SUITES, default="full")
    parser.add_argument("--only", nargs="+", default=[])
    parser.add_argument("--spend-real-funds", action="store_true")
    return parser


def missing_from(suite, platform, only, spec):
    """The names after --only that this suite doesn't have, each with the suites that do."""
    found = []
    for name in only:
        if not spec.parts(suite, platform, [name]):
            others = [other for other in SUITES if spec.parts(other, platform, [name])]
            found.append(f"{name} ({'only in ' + ', '.join(others) if others else 'not on ' + platform})")
    return found


def run_suite(options):
    """Returns the exit code and the folder of the report."""
    spec, began, started = Spec(), time.time(), now()
    password = os.environ.get("SANITY_PASSWORD") or secrets.token_urlsafe(16)
    device = find_device(options)
    if not device.runs_maestro:
        sanity_screen.refuse_the_rest(options, device)
    folder = new_folder(device, options.suite)
    print(f"Installing the app on {device.name}" if options.app else f"Building the app for {device.name}", flush=True)
    device.prepare(options)
    parts, money, stayed = spec.parts(options.suite, options.platform, options.only), [], []
    if options.suite == "mainnet":
        cases, money = mainnet.run(parts, spec, device, options, folder)
    elif not device.runs_maestro:
        cases = sanity_screen.run(parts, device, options)
    else:
        cases = run_parts(parts, lambda part: run_part(part, spec, device, options, password, folder, stayed))
    money += [("Faucet money that stayed", problem) for problem in stayed]
    write_report(folder, options.suite, cases, device, options, began, started, money)
    if options.suite == "selftest":
        return 0 if drills_are_right(cases) else 1, folder
    return exit_code(cases), folder


def run_parts(parts, run):
    """Runs the parts in order. When Maestro or the device breaks in one, the others still run and the report
    is still written. When nothing ran before it, nothing will, so the error goes up."""
    cases = []
    for part in parts:
        try:
            cases += run(part)
        except (DeviceError, maestro.MaestroError) as error:
            if not cases:
                raise
            print(error)
            cases += [report.Case(use_case["id"], part.title, "notRun", str(error).splitlines()[0].rstrip(":")) for use_case in part.use_cases]
    return cases


def exit_code(cases):
    """A run without a case has shown nothing, so it isn't a success either."""
    return 0 if cases and all(case.outcome == "passed" for case in cases) else 1


def write_report(folder, name, cases, device, options, began, started, more=()):
    version = releases.version_of(cases)
    report.write(
        folder, f"Sanity: {name.capitalize()} on {device.system}", cases, [*facts(cases, device, time.time() - began), *more],
        device.log(started), config_of(cases, options), releases.last(options.platform, besides=version),
    )
    device.copy_crash_reports(began, folder)
    print(f"\n{report.summary(cases)}")
    for case in cases:
        if case.outcome != "passed":
            print(f"  {report.TITLES[case.outcome]}: {case.id}. {case.reason}")


def commands():
    """What `sanity.py <name>` can do besides running a suite."""
    import doctor
    import lifecycle
    import release
    import setup_users

    return {"users": setup_users.main, "doctor": doctor.main, "lifecycle": lifecycle.main, "release": release.main}


def main():
    if sys.argv[1:] and not sys.argv[1].startswith("-"):
        command = commands().get(sys.argv[1])
        if command is None:
            print(f"There is no {sys.argv[1]}. Try: {', '.join(commands())}")
            return 2
        return command(sys.argv[2:])
    parser = suite_parser()
    options = parser.parse_args()
    if options.spend_real_funds != (options.suite == "mainnet"):
        parser.error("The Mainnet suite spends real funds. Start it with --suite mainnet --spend-real-funds")
    spec = Spec()
    known = spec.use_cases.keys() | spec.groups().keys() | {journey["id"] for journey in spec.catalog["journeys"]}
    if unknown := set(options.only) - known:
        parser.error(f"--only: the catalog has no {', '.join(sorted(unknown))}")
    if missing := missing_from(options.suite, options.platform, options.only, spec):
        parser.error(f"--only: the {options.suite} suite has no {', '.join(missing)}")
    problems = spec.problems() or [f"flows/{path} is out of date. Run generate_flows.py" for path in generate_flows.outdated(spec)]
    if problems:
        print("\n".join(problems))
        return 2
    try:
        code, folder = run_suite(options)
    except (DeviceError, builds.BuildError, maestro.MaestroError) as error:
        print(error)
        return 2
    print(f"Report: {folder.relative_to(REPO)}/report.md")
    return code


if __name__ == "__main__":
    sys.exit(main())
