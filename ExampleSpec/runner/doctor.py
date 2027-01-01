# Created by Ahmed Ragab
"""Checks what a run depends on, before a long one starts:

    python3 ExampleSpec/runner/sanity.py doctor --platform ios

The tools, the space on the disk, the catalog, and the long-lived test users: each one signs in and shows
what it holds. Everything that is missing comes with what to do about it.
"""

import shutil
import sys

import builds
import generate_flows
import maestro
import sanity
from app_session import SIGN_IN, AppSession
from devices import REPO, DeviceError, find_device
from generate_flows import path_of
from setup_users import ROLES, STATE
from spec import Spec
from test_users import TestUsers

LEAST_SPACE = 10
# The users that most runs need. Without the others, only their own cases don't run.
FUNDED = [role for role, use_cases in ROLES.items() if use_cases]
# These users only read, and the faucet needs its money more.
LEAST_NATIVE = {"api.getAssets.evm": 0.02, "api.getAssets.solana": 0.002}


def main(arguments):
    return check(sanity.argument_parser(__doc__).parse_args(arguments))


def check(options):
    """0 if everything is ready."""
    problems = list(check_machine())
    try:
        device = find_device(options)
        print(f"✓ {device.name} is ready")
        device.prepare(options)
        for role in FUNDED:
            problems += check_user(role, device, options)
    except (DeviceError, builds.BuildError, maestro.MaestroError) as error:
        problems.append(str(error))
    print("\n".join(["", *(f"✗ {problem}" for problem in problems)]) if problems else "\nEverything is ready")
    return 1 if problems else 0


def check_machine():
    try:
        print(f"✓ Maestro is at {maestro.command()}")
    except maestro.MaestroError as error:
        yield str(error)
    space = shutil.disk_usage(REPO).free // 10**9
    if space < LEAST_SPACE:
        yield f"Only {space} GB are free on the disk. A build needs about {LEAST_SPACE} GB"
    else:
        print(f"✓ {space} GB are free")
    spec = Spec()
    mistakes = spec.problems() or generate_flows.outdated(spec)
    if mistakes:
        yield f"The catalog or its flows need a fix: {', '.join(mistakes)}"
    else:
        print("✓ The catalog and its flows agree")


def check_user(role, device, options):
    """Signs a user in and reads what it holds."""
    setup = f"sanity.py users setup {role} --platform {options.platform} --backup-mode {options.backup_mode}"
    user = TestUsers().find(role, options.platform, options.environment, options.backup_mode)
    if user is None:
        return [f"There is no {role} user here. Make one with: {setup}"]
    spec = Spec()
    reads = [STATE, *LEAST_NATIVE]
    session = AppSession(device, options, user["username"], user["password"])
    result = session.run([SIGN_IN] + [path_of(spec.use_cases[id]) for id in reads])
    if result.problem:
        return [f"The {role} user has a problem. {result.problem}"]
    problems = []
    if not result.value_of(STATE)["onDevice"]:
        problems.append(f"The wallet of the {role} user isn't on {device.name}. Recover it with: {setup}")
    for id, least in LEAST_NATIVE.items():
        native = result.value_of(id)["nativeBalance"]
        if float(native["balance"]) < least:
            problems.append(f"The {role} user has only {native['balance']} {native['symbol']}. Top it up with: {setup}")
        else:
            print(f"✓ The {role} user has {native['balance']} {native['symbol']}")
    return problems


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
