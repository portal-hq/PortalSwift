# Created by Ahmed Ragab
"""Makes a long-lived test user, or tops up the one that is there:

    python3 ExampleSpec/runner/sanity.py users setup treasury --platform ios --backup-mode portal

It signs the user up, creates and backs up its wallet, asks the faucet for money, and saves the user in
test-users.local.json. The name and the password are only in that file: copy them to the password manager.
"""

import secrets
import sys
from datetime import date

import builds
import maestro
import sanity
from app_session import SIGN_IN, SIGN_UP, AppSession
from devices import DeviceError, find_device
from generate_flows import path_of
from spec import Spec
from test_users import FILE, TestUsers, describe

# What each role runs each time it is set up, after it has a wallet with a backup.
ROLES = {
    "treasury": ["send.fundWallet"],
    "read": ["send.fundWallet", "send.asset"],
    # A person does the rest, see TEST_USERS.md.
    "noah": [],
    "mainnet": [],
}
CREATE, BACK_UP, RECOVER, STATE = "wallet.create", "backup.password.backup", "backup.password.recover", "wallet.state"


def main(arguments):
    parser = sanity.argument_parser(__doc__)
    parser.add_argument("command", choices=["setup"])
    parser.add_argument("role", choices=list(ROLES))
    options = parser.parse_args(arguments)
    try:
        device = find_device(options)
        device.prepare(options)
        return setup(options.role, device, options)
    except (DeviceError, builds.BuildError, maestro.MaestroError) as error:
        print(error)
        return 2


def setup(role, device, options):
    spec, users = Spec(), TestUsers()
    flow = {id: path_of(use_case) for id, use_case in spec.use_cases.items()}
    user = users.find(role, options.platform, options.environment, options.backup_mode)
    if user is None:
        user = new_user(role, options)
        flows = [SIGN_UP, flow[CREATE], flow[BACK_UP], flow[STATE]]
    else:
        flows = [SIGN_IN] + ([] if device.lasting_id in user["devices"] else [flow[RECOVER]]) + [flow[STATE]]
    session = AppSession(device, options, user["username"], user["password"])
    result = session.run(flows)
    if result.problem:
        print(f"{describe(user).capitalize()} isn't ready. {result.problem}")
        return 1

    # Saved before it gets any money, so nothing is lost if the rest fails.
    user["addresses"] = result.value_of(STATE)["addresses"]
    user["devices"] = sorted({*user["devices"], device.lasting_id})
    users.save(user, facts_of(device, result.records[-1]))
    print(f"Saved {describe(user)} in {FILE.name}")

    if not ROLES[role]:
        print("It needs one more thing from you. See TEST_USERS.md")
        return 0
    result = session.run([flow[id] for id in ROLES[role]])
    if result.problem:
        print(f"It couldn't be funded. The faucet has a limit per day, so try again tomorrow. {result.problem}")
        return 1
    return 0


def new_user(role, options):
    return {
        "role": role,
        "platform": options.platform,
        "environment": options.environment,
        "backupMode": options.backup_mode,
        "account": "normal",
        "username": f"portal-{role}-{options.platform}-{secrets.token_hex(3)}",
        "password": secrets.token_urlsafe(16),
        "addresses": {},
        "devices": [],
        "notes": f"Made on {date.today()}",
    }


def facts_of(device, record):
    phone = record["config"]["device"]
    return {
        "name": device.name,
        "platform": device.platform,
        "id": device.lasting_id,
        "model": phone.get("model", ""),
        "osVersion": phone.get("osVersion", ""),
        "account": None,
        "hasScreenLock": False,
    }


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
