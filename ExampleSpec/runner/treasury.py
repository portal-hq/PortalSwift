# Created by Ahmed Ragab
"""Test money that the faucet doesn't give. The treasury user of the same device sends it."""

import json

from app_session import SIGN_IN, AppSession
from generate_flows import path_of
from spec import FOLDER
from test_users import TestUsers, describe, only_one_run


def sends_for(use_cases, environment):
    """What the treasury has to send before these use cases can run, by network."""
    networks = {need.removeprefix("funds:") for use_case in use_cases for need in use_case["requires"] if need.startswith("funds:")}
    data = json.loads((FOLDER / "data" / f"{environment}.json").read_text())
    return {send["network"]: send for send in data["TREASURY_SENDS"] if send["network"] in networks}


def hand_over(sends, addresses, device, options, use_cases):
    """Signs the treasury in and sends. Returns the reason for each network that got nothing."""
    user = TestUsers().find("treasury", options.platform, options.environment, options.backup_mode)
    if user is None:
        return {network: "There is no treasury user. See TEST_USERS.md" for network in sends}
    session = AppSession(device, options, user["username"], user["password"])
    problems = {}
    with only_one_run(f"treasury-{options.platform}"):
        start = session.run([SIGN_IN] + ([] if device.lasting_id in user["devices"] else [path_of(use_cases["backup.password.recover"])]))
        for network, send in sends.items():
            if start.problem:
                problems[network] = f"{describe(user).capitalize()} couldn't sign in. {start.problem}"
                continue
            inputs = f"to={addresses[send['address']]}&token={send['token']}&amount={send['amount']}&network={network}"
            sent = session.run([path_of(use_cases[send["useCase"]])], INPUTS=inputs)
            if sent.problem:
                problems[network] = f"The treasury couldn't send {send['amount']} {send['token']}. {sent.problem}"
    return problems
