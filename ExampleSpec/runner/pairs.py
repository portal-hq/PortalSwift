# Created by Ahmed Ragab
"""Journeys of two users who take turns on one device: the owner approves, and the delegate spends."""

from itertools import groupby
from urllib.parse import urlencode

import faucet
import report
from app_session import SIGN_IN, SIGN_UP, AppSession
from generate_flows import path_of

# Both users run a journey up to here, which gives them a wallet, funds and their addresses.
READY = "wallet.state"


def user_of(use_case):
    """The delegate runs what needs an approval of someone else, and the owner the rest."""
    return "delegate" if "delegation" in use_case["requires"] else "owner"


def family_of(use_cases):
    networks = [field["default"] for use_case in use_cases for field in use_case["inputs"] if field["name"] == "network"]
    return networks[0].split(":")[0]


def run(part, names, spec, device, options, password, pictures):
    """The cases of the journey, and why money of the faucet stayed. `names` has the username of each of the two."""
    ids = [use_case["id"] for use_case in part.use_cases]
    first, rest = part.use_cases[: ids.index(READY) + 1], part.use_cases[ids.index(READY) + 1 :]
    sessions = {who: AppSession(device, options, name, password, pictures=pictures / who) for who, name in names.items()}

    addresses, result = {}, None

    def give_back():
        return list(filter(None, (faucet.give_back(session, spec, [SIGN_IN]) for session in sessions.values())))

    for who in ("delegate", "owner"):
        result = sessions[who].run([SIGN_UP, *map(path_of, first)])
        if who == "delegate" and result.problem:
            return [report.Case(id, part.title, "notRun", f"The delegate isn't ready. {result.problem}") for id in ids], give_back()
        if not result.problem:
            addresses[who] = result.value_of(READY)["addresses"][family_of(rest)]

    records, turns = result.records, groupby(rest, key=user_of)
    while not result.problem and (turn := next(turns, None)):
        who, use_cases = turn
        result = sessions[who].run([SIGN_IN, *map(path_of, use_cases)], INPUTS=urlencode(addresses))
        records += result.records
    return report.judge_journey(ids, part.title, records, result.problem), give_back()
